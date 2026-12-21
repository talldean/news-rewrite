import Foundation

/// A part of the news the user can browse: top stories or one topic.
struct NewsSection: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let symbol: String

    static let top = NewsSection(id: "TOP", name: "Top stories", symbol: "newspaper")

    static let all: [NewsSection] = [
        top,
        NewsSection(id: "WORLD", name: "World", symbol: "globe"),
        NewsSection(id: "NATION", name: "National", symbol: "building.columns"),
        NewsSection(id: "BUSINESS", name: "Business", symbol: "chart.line.uptrend.xyaxis"),
        NewsSection(id: "TECHNOLOGY", name: "Technology", symbol: "cpu"),
        NewsSection(id: "SCIENCE", name: "Science", symbol: "atom"),
        NewsSection(id: "HEALTH", name: "Health", symbol: "cross.case"),
        NewsSection(id: "SPORTS", name: "Sports", symbol: "sportscourt"),
        NewsSection(id: "ENTERTAINMENT", name: "Entertainment", symbol: "film"),
    ]
}

/// One story as a source listed it, before the app has read the article.
struct Story: Identifiable, Hashable, Sendable {
    let id: String
    let originalTitle: String
    let publisher: String
    /// The publisher's site, for example `www.reuters.com`.
    let publisherHost: String
    /// Where the source says the article is. For an aggregator this may be a redirect.
    let link: URL
    let date: Date?
    /// Other publishers' articles on the same story, when the source groups them.
    var alternates: [Coverage] = []
    /// Set by the server on stories that report the same event: they share
    /// this value, and the list shows them as one row.
    var group: String? = nil
}

/// One publisher's article on a story.
struct Coverage: Hashable, Sendable {
    let title: String
    let publisher: String
    let link: URL
}

enum Paywall: String, Codable, Sendable {
    case free
    case paywalled
    /// The page gave mixed or too few signals to say.
    case unsure
}

/// What the app learned by reading one article. Saved between launches.
struct StoryResult: Codable, Equatable, Sendable {
    /// The rewritten headline; `nil` when the original is kept.
    var headline: String?
    var paywall: Paywall
    /// The publisher's own address for the article, once the redirect was followed.
    var articleURL: URL?
    /// False when the page could not be loaded or read.
    var wasRead: Bool
    /// The article's lead picture, when the publisher names one.
    var imageURL: URL?
    /// Set when another publisher's free article is shown in place of the
    /// listed one, which was paywalled or unreadable.
    var shownTitle: String?
    var shownPublisher: String?
}
