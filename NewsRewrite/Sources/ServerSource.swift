import Foundation

/// The News Rewrite server: publisher feeds that were read and rewritten
/// ahead of time, so stories arrive with their results.
///
/// Stories the server could not read arrive without a result, and the app
/// reads those itself. If the server cannot be reached at all, `fallback`
/// supplies the section instead.
struct ServerSource: NewsSource {
    let name = "News Rewrite server"
    let baseURL: URL
    var fallback: (any NewsSource)?

    /// The server's address from the build settings; `nil` when none is set.
    static let configuredURL: URL? = {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "NewsServerURL") as? String,
              let url = URL(string: value), url.scheme?.hasPrefix("http") == true, url.host != nil
        else { return nil }
        return url
    }()

    /// The server when the build names one, otherwise Google News on the phone.
    static func preferred() -> any NewsSource {
        guard let url = configuredURL else { return GoogleNewsSource() }
        return ServerSource(baseURL: url, fallback: GoogleNewsSource())
    }

    func stories(for section: NewsSection) async throws -> [Story] {
        try await listing(for: section).stories
    }

    func listing(for section: NewsSection) async throws -> Listing {
        do {
            return try await fetch(section, refreshing: false)
        } catch {
            guard let fallback else { throw error }
            var listing = try await fallback.listing(for: section)
            listing.notice = "The News Rewrite server isn't responding. Showing \(fallback.name) instead, with headlines worked out on this phone."
            return listing
        }
    }

    /// Tells the server's log that a story was opened, so its statistics
    /// count the publisher. Sends the section and the server's story ID and
    /// nothing else; a story the server did not supply is not reported.
    static func reportOpened(_ story: Story, in section: NewsSection) {
        guard let server = configuredURL, story.id.hasPrefix(storyPrefix) else { return }
        var request = URLRequest(url: server.appending(path: "v1/views"), timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpBody = try? JSONEncoder().encode(
            ["section": section.id, "id": String(story.id.dropFirst(storyPrefix.count))])
        // A lost count does not matter, so the answer is ignored.
        Task { _ = try? await URLSession.shared.data(for: request) }
    }

    /// Tells the server's log which headlines came on screen, in one request.
    static func reportSeen(_ ids: [String], in sectionID: String) {
        guard let server = configuredURL, !ids.isEmpty else { return }
        struct Report: Encodable {
            let section: String
            let ids: [String]
        }
        var request = URLRequest(url: server.appending(path: "v1/seen"), timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpBody = try? JSONEncoder().encode(Report(section: sectionID, ids: ids))
        Task { _ = try? await URLSession.shared.data(for: request) }
    }

    /// The server's own ID for a story, or `nil` for one it did not supply.
    static func serverID(of story: Story) -> String? {
        story.id.hasPrefix(storyPrefix) ? String(story.id.dropFirst(storyPrefix.count)) : nil
    }

    /// Marks a story's ID as the server's.
    private static let storyPrefix = "server-"

    func refreshed(_ section: NewsSection) async -> Listing? {
        try? await fetch(section, refreshing: true)
    }

    /// With `refreshing`, asks the server to read the section's feeds and
    /// new articles now, which can take a minute, and returns the result.
    private func fetch(_ section: NewsSection, refreshing: Bool) async throws -> Listing {
        var url = baseURL.appending(path: "v1/sections/\(section.id)")
        if refreshing { url.append(path: "refresh") }
        var request = URLRequest(url: url, timeoutInterval: refreshing ? 120 : 10)
        if refreshing { request.httpMethod = "POST" }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601WithFractionalSeconds
        let page = try decoder.decode(Page.self, from: data)

        var listing = Listing(stories: [])
        listing.needsDeviceRewriter = false
        let age = page.checked?.distance(to: .now) ?? 0
        listing.isOutOfDate = !refreshing && age > Self.refreshAfter
        if let checked = page.checked, age > Self.staleAfter {
            let age = checked.formatted(.relative(presentation: .named))
            listing.notice = "The News Rewrite server last refreshed this section \(age). New stories may be missing."
        }
        for item in page.stories {
            listing.stories.append(Story(
                id: "server-\(item.id)",
                originalTitle: item.title,
                publisher: item.publisher,
                publisherHost: item.host,
                link: item.link,
                date: item.date,
                group: item.group
            ))
            if let result = item.result {
                listing.results["server-\(item.id)"] = StoryResult(
                    headline: result.headline,
                    paywall: result.paywall,
                    articleURL: item.link,
                    wasRead: result.wasRead,
                    imageURL: result.imageURL
                )
            }
        }
        return listing
    }

    /// The server's longest planned gap is six hours, overnight; past this
    /// it has missed a turn.
    private static let staleAfter: TimeInterval = 7 * 3600
    /// Older than this, the app asks the server to refresh the section.
    /// The server applies the same limit.
    private static let refreshAfter: TimeInterval = 30 * 60

    private struct Page: Decodable {
        /// When the server last looked at this section's feeds.
        let checked: Date?
        let stories: [Item]
    }

    private struct Item: Decodable {
        let id: String
        let title: String
        let publisher: String
        let host: String
        let link: URL
        let date: Date?
        let result: Result?
        /// Shared by stories that report the same event; absent on the rest.
        let group: String?
    }

    private struct Result: Decodable {
        let headline: String?
        let paywall: Paywall
        let wasRead: Bool
        let imageURL: URL?
    }
}

extension JSONDecoder.DateDecodingStrategy {
    /// JavaScript's `toISOString()` form, for example `2026-12-16T14:35:21.426Z`.
    static let iso8601WithFractionalSeconds = custom { decoder in
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a date: \(text)"))
        }
        return date
    }
}
