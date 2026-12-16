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
}

extension NewsSource {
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
