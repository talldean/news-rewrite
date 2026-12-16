import Foundation
import UIKit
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
    /// The address of the picture the publisher nominates for link previews.
    var image: String?

    var imageURL: URL? {
        guard let image, let url = URL(string: image), url.scheme == "https" else { return nil }
        return url
    }
}

enum ArticleLoaderError: Error {
    /// The aggregator's redirect never reached a publisher.
    case redirectNotFollowed
    case unreadable
}

/// Opens article pages in a hidden web view and reads them, one page at a
/// time. Use several loaders to read several pages at once.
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
    private var poll: Task<Void, Never>?

    /// Longest time to give one page.
    private let timeout: Duration = .seconds(20)
    /// Longest time to wait for an aggregator's redirect to reach the publisher.
    private let redirectTimeout: Duration = .seconds(12)
    /// Pause after a publisher page finishes loading, for scripts that fill in the article.
    private let settleTime: Duration = .seconds(1)
    /// How often to check a loading page for its article text.
    private let pollInterval: Duration = .milliseconds(500)
    /// Enough article text to stop waiting for the rest of the page.
    private static let enoughText = 1500

    func read(_ url: URL) async throws -> PageReading {
        let webView = await preparedWebView()
        webView.load(URLRequest(url: url, timeoutInterval: 20))

        let deadline = Task {
            try? await Task.sleep(for: timeout)
            if !Task.isCancelled { finishWaiting() }
        }
        // A redirect that hasn't left the aggregator by now has stalled.
        // Give up early so the caller can try again.
        let redirectDeadline = Task {
            try? await Task.sleep(for: redirectTimeout)
            // Still loading means the publisher is answering slowly, which is not a stall.
            if !Task.isCancelled, !webView.isLoading, webView.url.map(Self.isAggregator) ?? true { finishWaiting() }
        }
        await withCheckedContinuation { waiting = $0 }
        deadline.cancel()
        redirectDeadline.cancel()
        defer {
            // Drop the page so its scripts and media stop running.
            webView.stopLoading()
            webView.loadHTMLString("", baseURL: nil)
        }

        guard let landed = webView.url, !Self.isAggregator(landed) else {
            log.notice("Redirect not followed for \(url.lastPathComponent.prefix(16), privacy: .public)")
            throw ArticleLoaderError.redirectNotFollowed
        }
        guard let json = try await webView.evaluateJavaScript(Self.extractionScript) as? String,
              let reading = try? JSONDecoder().decode(PageReading.self, from: Data(json.utf8)) else {
            throw ArticleLoaderError.unreadable
        }
        log.info("Read \(reading.text.count) characters from \(reading.url.host() ?? "?", privacy: .public)")
        return reading
    }

    /// Removes the web view from the window when the loader is no longer needed.
    func discard() {
        webView?.removeFromSuperview()
        webView = nil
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
        if let rules = await Self.textOnlyRules.value {
            configuration.userContentController.add(rules)
        }
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        // WebKit slows scripts in web views that are not on screen, which
        // stalls the aggregator's redirect. Sitting behind the app's own
        // views, fully covered, counts as on screen.
        let window = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
        window?.insertSubview(webView, at: 0)
        self.webView = webView
        return webView
    }

    /// Compiled once and shared by every loader.
    private static let textOnlyRules = Task { @MainActor in
        try? await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "TextOnly", encodedContentRuleList: blockingRules)
    }

    private static func isAggregator(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return true }
        return host == "google.com" || host.hasSuffix(".google.com")
    }

    private func finishWaiting() {
        settle?.cancel()
        settle = nil
        poll?.cancel()
        poll = nil
        waiting?.resume()
        waiting = nil
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // The publisher's page has started arriving. Most of what follows is
        // adverts and trackers, so take the article as soon as its text is
        // there and has stopped growing, without waiting for the rest.
        guard let url = webView.url, !Self.isAggregator(url), waiting != nil else { return }
        poll?.cancel()
        poll = Task {
            var last = -1
            while !Task.isCancelled {
                try? await Task.sleep(for: pollInterval)
                if Task.isCancelled { return }
                let length = (try? await webView.evaluateJavaScript(Self.lengthScript)) as? Int ?? 0
                if Task.isCancelled { return }
                if length >= Self.enoughText, length == last {
                    finishWaiting()
                    return
                }
                last = length
            }
        }
    }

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

    /// The number of characters of paragraph text in the article so far.
    private static let lengthScript = """
        (() => {
            const root = document.querySelector('article')
                || document.querySelector('[itemprop="articleBody"]')
                || document.querySelector('main')
                || document.body;
            if (!root) { return 0; }
            let total = 0;
            for (const p of root.querySelectorAll('p')) { total += p.innerText.length; }
            return total;
        })()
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
                hasWallElement: !!element,
                image: (document.querySelector('meta[property="og:image"], meta[name="twitter:image"]') || {}).content || null
            });
        })()
        """
}
