import Foundation
import Observation

/// The publishers this reader pays for, kept on this device only.
///
/// A subscribed publisher's stories are shown even when paywalled stories are
/// hidden. Nothing here is sent anywhere: the server still reads every
/// article as an anonymous reader, and the reader signs in to the publisher
/// themselves when they open one of its stories.
@MainActor
@Observable
final class Subscriptions {
    static let shared = Subscriptions()

    /// The subscribed publishers' sites, such as "newsweek.com".
    private(set) var hosts: Set<String>

    private static let key = "subscribedPublishers"

    private init() {
        hosts = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
    }

    /// True for a subscribed site and for any subdomain of it.
    func includes(host: String) -> Bool {
        let host = Self.normalized(host)
        return !host.isEmpty && hosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    func set(_ subscribed: Bool, host: String) {
        let host = Self.normalized(host)
        guard !host.isEmpty else { return }
        if subscribed {
            hosts.insert(host)
        } else {
            hosts.remove(host)
        }
        UserDefaults.standard.set(hosts.sorted(), forKey: Self.key)
    }

    /// Lower case, without a leading "www.", so one entry covers the site.
    static func normalized(_ host: String) -> String {
        let host = host.lowercased()
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
