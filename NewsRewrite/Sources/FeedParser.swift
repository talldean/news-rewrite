import Foundation

/// One entry of an RSS 2.0 or Atom feed, with nothing source-specific applied.
struct FeedItem: Sendable {
    var title = ""
    var link: URL?
    var guid: String?
    var date: Date?
    var summary = ""
    /// The description as the feed gave it, markup included.
    var summaryHTML = ""
    /// RSS `<source>`: the original publisher, when the feed is an aggregator's.
    var sourceName: String?
    var sourceURL: URL?
}

/// Parses RSS 2.0 and Atom feeds.
final class FeedParser: NSObject, XMLParserDelegate {
    private var items: [FeedItem] = []
    private var current: FeedItem?
    private var text = ""

    static func parse(_ data: Data) throws -> [FeedItem] {
        let delegate = FeedParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw parser.parserError ?? URLError(.cannotParseResponse)
        }
        return delegate.items
    }

    // MARK: XMLParserDelegate

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        text = ""
        switch elementName {
        case "item", "entry":
            current = FeedItem()
        case "link":
            // Atom puts the address in an attribute; prefer the "alternate" link.
            if let href = attributeDict["href"], let url = URL(string: href) {
                let rel = attributeDict["rel"] ?? "alternate"
                if rel == "alternate" || current?.link == nil { current?.link = url }
            }
        case "source":
            current?.sourceURL = attributeDict["url"].flatMap(URL.init(string:))
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        guard current != nil else { return }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "title":
            current?.title = value.plainText
        case "description", "summary":
            if current?.summary.isEmpty == true {
                current?.summary = value.plainText
                current?.summaryHTML = value
            }
        case "link":
            if let url = URL(string: value), url.scheme?.hasPrefix("http") == true { current?.link = url }
        case "guid", "id":
            if !value.isEmpty { current?.guid = value }
        case "pubDate", "published", "updated", "dc:date":
            if current?.date == nil { current?.date = Self.date(from: value) }
        case "source":
            if !value.isEmpty { current?.sourceName = value }
        case "item", "entry":
            if let item = current, !item.title.isEmpty { items.append(item) }
            current = nil
        default:
            break
        }
    }

    // MARK: Dates

    private static func date(from string: String) -> Date? {
        guard !string.isEmpty else { return nil }
        if let date = try? Date(string, strategy: .iso8601) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "dd MMM yyyy HH:mm:ss Z", "yyyy-MM-dd'T'HH:mm:ss.SSSZ"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: string) { return date }
        }
        return nil
    }
}

extension String {
    /// The string with HTML tags removed and the common entities decoded.
    var plainText: String {
        var result = replacing(/<[^>]+>/, with: " ")
        let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&nbsp;": " "]
        for (entity, character) in entities {
            result = result.replacingOccurrences(of: entity, with: character)
        }
        return result.replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
