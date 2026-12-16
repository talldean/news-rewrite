import Foundation

/// Decides whether an article is behind a paywall from what the loader saw.
///
/// Best effort. The loader visits as a new reader with no cookies, so a
/// metered paywall ("3 free articles a month") can look free here.
enum PaywallDetector {
    /// Below this many characters, a news article was probably cut off.
    private static let shortArticle = 1200

    static func classify(_ page: PageReading) -> Paywall {
        let isShort = page.text.count < shortArticle

        // The publisher says so itself.
        if page.declaredFree == false { return .paywalled }
        // The page asks the reader to subscribe to carry on.
        if page.hasWallWording { return isShort ? .paywalled : .unsure }
        // A paywall element with a cut-off article. With a full article the
        // element is usually an unused template, so it is ignored.
        if page.hasWallElement && isShort { return .paywalled }
        if page.declaredFree == true { return .free }
        // Nothing says paywall, but too little text to be confident.
        return isShort ? .unsure : .free
    }

    /// True when a paywall cut the article off, leaving too little to base a headline on.
    static func isCutOff(_ page: PageReading, paywall: Paywall) -> Bool {
        paywall == .paywalled && page.text.count < 2 * shortArticle
    }
}

/// Checks that the text the loader extracted is the article the headline belongs to.
///
/// Paywall, consent and error pages often show other stories or subscription
/// offers. Rewriting from those would put a false headline on the story.
enum ArticleMatch {
    private static let commonWords: Set<String> = [
        "that", "this", "with", "from", "after", "over", "into", "says", "said", "have", "will",
        "their", "what", "here", "about", "more", "than", "when", "were", "been", "they", "your",
    ]

    static func isAbout(title: String, text: String) -> Bool {
        let words = Set(title.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { $0.count >= 4 && !commonWords.contains($0) })
        guard !words.isEmpty else { return true }
        let text = text.lowercased()
        let found = words.filter { text.contains($0) }.count
        // Most of the headline's distinctive words should appear in its own article.
        return found >= min(2, words.count) && Double(found) / Double(words.count) >= 0.5
    }
}
