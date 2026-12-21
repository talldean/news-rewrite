import Foundation

/// Publishers known to have no paywall. Their stories are never flagged
/// "Paywall" or "May be paywalled", whatever the page's signals suggested.
///
/// The paywall check is a guess from what a page contains, and some free
/// sites trip it. Add a publisher here when it does. An entry matches the
/// domain itself and any subdomain of it.
enum FreePublishers {
    static let domains: Set<String> = [
        "abcnews.go.com", "abcnews.com",
        "aljazeera.com",
        "npr.org",
    ]

    static func includes(host: String) -> Bool {
        let host = host.lowercased()
        return domains.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
