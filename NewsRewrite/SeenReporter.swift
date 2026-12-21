import Foundation

/// Reports headlines that came on screen to the server's log.
///
/// Each headline counts once per device: the IDs already reported are kept
/// in the app's settings. Reports go out in batches a few seconds apart, so
/// a long scroll is a handful of requests.
@MainActor
final class SeenReporter {
    static let shared = SeenReporter()

    private static let key = "seenHeadlines"
    /// How many reported IDs are remembered; the oldest are dropped first.
    private static let limit = 3000
    private static let delay = Duration.seconds(4)

    /// Reported IDs, oldest first, with a set for quick lookup.
    private var order: [String]
    private var seen: Set<String>
    /// IDs waiting to be sent, by section.
    private var unsent: [String: [String]] = [:]
    private var sending: Task<Void, Never>?

    private init() {
        order = UserDefaults.standard.stringArray(forKey: Self.key) ?? []
        seen = Set(order)
    }

    func note(_ story: Story, in section: NewsSection) {
        guard let id = ServerSource.serverID(of: story), seen.insert(id).inserted else { return }
        order.append(id)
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
        if order.count > Self.limit {
            order.removeFirst(order.count - Self.limit)
            seen = Set(order)
        }
        UserDefaults.standard.set(order, forKey: Self.key)
    }
}
