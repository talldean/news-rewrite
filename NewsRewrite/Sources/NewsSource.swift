import Foundation

/// Somewhere headlines come from.
///
/// Version 1 has one implementation, `GoogleNewsSource`. Other aggregators
/// (Bing News) or direct publisher feeds can be added by conforming to this
/// protocol; everything after the fetch treats all sources alike.
protocol NewsSource: Sendable {
    var name: String { get }

    /// The current stories for a section, newest or most prominent first.
    func stories(for section: NewsSection) async throws -> [Story]

    /// The stories, plus results for any the source has already read and
    /// rewritten. Sources that only list stories use the default.
    func listing(for section: NewsSection) async throws -> Listing

    /// Asks the source to bring a section up to date and returns it. Only
    /// called after `listing(for:)` reported the section as out of date.
    /// `nil` when the source cannot do this or the attempt failed.
    func refreshed(_ section: NewsSection) async -> Listing?
}

/// A section's stories and whatever the source already knows about them.
struct Listing: Sendable {
    var stories: [Story]
    var results: [Story.ID: StoryResult] = [:]
    /// Something the reader should know about where this came from, such as
    /// the usual source being out of reach.
    var notice: String?
    /// False when the source rewrote the headlines itself, so it does not
    /// matter whether this device can.
    var needsDeviceRewriter = true
    /// True when the source could fetch something newer if asked to.
    var isOutOfDate = false
}

extension NewsSource {
    func listing(for section: NewsSection) async throws -> Listing {
        Listing(stories: try await stories(for: section))
    }

    func refreshed(_ section: NewsSection) async -> Listing? { nil }

    /// Downloads a feed. Shared by every source that reads RSS or Atom.
    func download(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/rss+xml, application/atom+xml, application/xml, text/xml", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
