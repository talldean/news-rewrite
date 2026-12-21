import Foundation

/// Remembers which headlines have come on screen on this device, and reports
/// new ones to the server's log.
///
/// Each headline is reported once: the time it was first seen is kept in the
/// app's settings, which also lets the list dim headlines from an earlier
/// visit. Reports go out in batches a few seconds apart, so a long scroll is
/// a handful of requests.
@MainActor
final class SeenReporter {
    static let shared = SeenReporter()

    private static let key = "seenHeadlineTimes"
    /// The setting an earlier version used: the IDs alone.
    private static let oldKey = "seenHeadlines"
    /// How many headlines are remembered; the oldest are dropped first.
    private static let limit = 3000
    private static let delay = Duration.seconds(4)
    /// A headline first seen longer ago than this is drawn dimmed.
    private static let oldAfter: TimeInterval = 30 * 60

    /// When each headline first came on screen, by the server's story ID.
    private var firstSeen: [String: Date]
    /// IDs waiting to be sent, by section.
    private var unsent: [String: [String]] = [:]
    private var sending: Task<Void, Never>?

    private init() {
        let defaults = UserDefaults.standard
        let saved = defaults.dictionary(forKey: Self.key) as? [String: Double] ?? [:]
        firstSeen = saved.mapValues(Date.init(timeIntervalSince1970:))
        for id in defaults.stringArray(forKey: Self.oldKey) ?? [] where firstSeen[id] == nil {
            firstSeen[id] = .now
        }
        defaults.removeObject(forKey: Self.oldKey)
    }

    /// Whether the headline was on screen on an earlier visit.
    func wasSeenEarlier(_ story: Story) -> Bool {
        guard let id = ServerSource.serverID(of: story), let date = firstSeen[id] else { return false }
        return date.distance(to: .now) > Self.oldAfter
    }

    func note(_ story: Story, in section: NewsSection) {
        guard let id = ServerSource.serverID(of: story), firstSeen[id] == nil else { return }
        firstSeen[id] = .now
        unsent[section.id, default: []].append(id)
        guard sending == nil else { return }
        sending = Task {
            try? await Task.sleep(for: Self.delay)
            send()
        }
    }

    private func send() {
        sending = nil
        for (section, ids) in unsent {
            for start in stride(from: 0, to: ids.count, by: 100) {
                ServerSource.reportSeen(Array(ids[start..<min(start + 100, ids.count)]), in: section)
            }
        }
        unsent.removeAll()
        if firstSeen.count > Self.limit {
            let newest = firstSeen.sorted { $0.value > $1.value }.prefix(Self.limit)
            firstSeen = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        }
        UserDefaults.standard.set(firstSeen.mapValues(\.timeIntervalSince1970), forKey: Self.key)
    }
}
