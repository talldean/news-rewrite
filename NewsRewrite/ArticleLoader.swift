import Foundation
import WebKit
import os

/// What the loader found on an article page.
struct PageReading: Decodable, Sendable {
    /// The page's address after all redirects.
    var url: URL
    /// The article's paragraphs, joined by newlines.
    var text: String
    /// The publisher's own `isAccessibleForFree` metadata, when the page has it.
    var declaredFree: Bool?
    /// The visible text contains wording such as "subscribe to continue reading".
    var hasWallWording: Bool
    /// The page contains an element named like a paywall.
    var hasWallElement: Bool
}

enum ArticleLoaderError: Error {
    /// The aggregator's redirect never reached a publisher.
    case redirectNotFollowed
    case unreadable
}

/// Opens article pages in one hidden web view and reads them.
///
/// A real web view is used because aggregator links (Google News) only reach
/// the publisher by running the redirect page's JavaScript, and because many
/// publishers build the article in the browser.
@MainActor
final class ArticleLoader: NSObject, WKNavigationDelegate {
    private let log = Logger(subsystem: "NewsRewrite", category: "ArticleLoader")
    private var webView: WKWebView?
    private var waiting: CheckedContinuation<Void, Never>?
    private var settle: Task<Void, Never>?

    /// Longest time to give one page.
    private let timeout: Duration = .seconds(25)
    /// Pause after a publisher page finishes loading, for scripts that fill in the article.
    private let settleTime: Duration = .seconds(1.5)

    func read(_ url: URL) async throws -> PageReading {
        let webView = await preparedWebView()
        webView.load(URLRequest(url: url, timeoutInterval: 20))

        let deadline = Task {
            try? await Task.sleep(for: timeout)
            if !Task.isCancelled { finishWaiting() }
        }
        await withCheckedContinuation { waiting = $0 }
        deadline.cancel()
        defer {
            // Drop the page so its scripts and media stop running.
            webView.stopLoading()
            webView.loadHTMLString("", baseURL: nil)
        }

        guard let landed = webView.url, !Self.isAggregator(landed) else {
            log.notice("Redirect not followed: \(url.absoluteString, privacy: .public)")
            throw ArticleLoaderError.redirectNotFollowed
        }
        guard let json = try await webView.evaluateJavaScript(Self.extractionScript) as? String,
              let reading = try? JSONDecoder().decode(PageReading.self, from: Data(json.utf8)) else {
            throw ArticleLoaderError.unreadable
        }
        log.info("Read \(reading.text.count) characters from \(reading.url.host() ?? "?", privacy: .public)")
        return reading
    }

    // MARK: Web view

    private func preparedWebView() async -> WKWebView {
        if let webView { return webView }
        let configuration = WKWebViewConfiguration()
        // No stored cookies: each article is visited as a new reader and nothing follows the user around.
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        // Present as Safari; some sites serve an "unsupported browser" page otherwise.
        configuration.applicationNameForUserAgent = "Version/26.0 Mobile/15E148 Safari/604.1"
        // Only the text is needed, so skip images, video and fonts.
        if let rules = try? await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "TextOnly", encodedContentRuleList: Self.blockingRules) {
            configuration.userContentController.add(rules)
        }
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        webView.navigationDelegate = self
        self.webView = webView
        return webView
    }

    private static func isAggregator(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return true }
        return host == "google.com" || host.hasSuffix(".google.com")
    }

    private func finishWaiting() {
        settle?.cancel()
        settle = nil
        waiting?.resume()
        waiting = nil
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Still on the aggregator's redirect page: its script is about to move on.
        guard let url = webView.url, !Self.isAggregator(url), waiting != nil else { return }
        settle?.cancel()
        settle = Task {
            try? await Task.sleep(for: settleTime)
            if !Task.isCancelled { finishWaiting() }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    private func handle(_ error: Error) {
        // A redirect cancels the navigation before it; that is not a failure.
        if (error as? URLError)?.code == .cancelled { return }
        finishWaiting()
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        // Never leave the web: no App Store, mail or app links.
        switch navigationAction.request.url?.scheme {
        case "http", "https", "about": .allow
        default: .cancel
        }
    }

    // MARK: Scripts

    private static let blockingRules = """
        [{"trigger": {"url-filter": ".*", "resource-type": ["image", "media", "font"]},
          "action": {"type": "block"}}]
        """

    private static let extractionScript = """
        (() => {
            const metadata = [...document.querySelectorAll('script[type="application/ld+json"]')]
                .map(s => s.textContent).join(' ');
            const declared = metadata.match(/"isAccessibleForFree"\\s*:\\s*"?(true|false)"?/i);
            const root = document.querySelector('article')
                || document.querySelector('[itemprop="articleBody"]')
                || document.querySelector('main')
                || document.body;
            let text = [...root.querySelectorAll('p')]
                .map(p => p.innerText.trim())
                .filter(t => t.length > 40)
                .join('\\n');
            if (text.length < 400) {
                text = [...document.body.querySelectorAll('p')]
                    .map(p => p.innerText.trim())
                    .filter(t => t.length > 40)
                    .join('\\n');
            }
            const wording = /subscribe to (continue|keep) reading|subscribe to read|to continue reading|already a subscriber|this (article|story|content) is (for|exclusive to) subscribers|subscribers only|subscriber-only|unlock this (article|story)|reached your (free )?(article )?limit|create (a |your )?free account to (continue|read|keep)/i;
            const element = document.querySelector(
                '[class*="paywall" i], [id*="paywall" i], [data-testid*="paywall" i], [class*="regwall" i], [id*="regwall" i]');
            return JSON.stringify({
                url: location.href,
                text: text.slice(0, 12000),
                declaredFree: declared ? declared[1].toLowerCase() === 'true' : null,
                hasWallWording: wording.test(document.body.innerText || ''),
                hasWallElement: !!element
            });
        })()
        """
}
