import Foundation

/// Google News' public RSS feeds, for the device's region and language.
///
/// The article links in these feeds are Google redirects. They are passed on
/// as they are; `ArticleLoader` follows them when it opens the page.
struct GoogleNewsSource: NewsSource {
    let name = "Google News"
    var region: String
    var language: String

    init(locale: Locale = .current) {
        region = locale.region?.identifier ?? "US"
        language = locale.language.languageCode?.identifier ?? "en"
    }

    func feedURL(for section: NewsSection) -> URL {
        var components = URLComponents(string: "https://news.google.com/rss")!
        if section != .top {
            components.path += "/headlines/section/topic/\(section.id)"
        }
        components.queryItems = [
            URLQueryItem(name: "hl", value: "\(language)-\(region)"),
            URLQueryItem(name: "gl", value: region),
            URLQueryItem(name: "ceid", value: "\(region):\(language)"),
        ]
        return components.url!
    }

    func stories(for section: NewsSection) async throws -> [Story] {
        let data = try await download(feedURL(for: section))
        return try FeedParser.parse(data).compactMap { item in
            guard let link = item.link else { return nil }
            let publisher = item.sourceName ?? ""
            // Google appends " - Publisher" to every title.
            var title = item.title
            if !publisher.isEmpty, title.hasSuffix(" - \(publisher)") {
                title = String(title.dropLast(publisher.count + 3))
            }
            return Story(
                id: item.guid ?? link.absoluteString,
                originalTitle: title,
                publisher: publisher,
                publisherHost: item.sourceURL?.host() ?? "",
                link: link,
                date: item.date
            )
        }
    }
}
