import SwiftUI

/// What the server's log says about each publisher: how many of its stories
/// were loaded and opened, and how often its headlines were rewritten.
struct StatisticsView: View {
    enum Range: String, CaseIterable, Identifiable {
        case week = "7 days", month = "30 days", all = "Everything"
        var id: Self { self }
        var days: Int? {
            switch self {
            case .week: 7
            case .month: 30
            case .all: nil
            }
        }
    }

    @State private var range = Range.month
    @State private var statistics: Statistics?
    @State private var failed = false

    var body: some View {
        List {
            Section {
                Picker("Period", selection: $range) {
                    ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                if let statistics { Text(summary(of: statistics)) }
            }

            if let statistics {
                counted("Stories loaded",
                        about: "How many stories from each publisher the server put into the lists.",
                        rows: statistics.publishers, by: \.loaded)
                counted("Headlines seen",
                        about: "How many headlines from each publisher came on screen, here or on the web page. Each counts once per device.",
                        rows: statistics.publishers, by: \.seen)
                counted("Stories opened",
                        about: "How many stories from each publisher were opened, here or on the web page.",
                        rows: statistics.publishers, by: \.viewed)
                openRate(statistics.publishers)
                rewritten(statistics.publishers)
                Section {
                } footer: {
                    Text(versions(server: statistics.version))
                        .frame(maxWidth: .infinity)
                }
            } else if failed {
                Label("Couldn't load statistics. Pull down to try again.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            } else {
                HStack {
                    ProgressView()
                    Text("Loading statistics…").foregroundStyle(.secondary)
                }
            }
        }
        // The list style that lets a section fold from its heading.
        .listStyle(.sidebar)
        .navigationTitle("Statistics")
        .task(id: range) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        guard let url = ServerSource.configuredURL else {
            failed = true
            return
        }
        let range = range
        do {
            // SwiftUI cancels this view's task while the screen settles into
            // place, so the request runs in a task of its own.
            let loaded = try await Task { try await Statistics.fetch(from: url, days: range.days) }.value
            // An answer for a period the reader has since left is dropped.
            guard range == self.range else { return }
            statistics = loaded
            failed = false
        } catch {
            // Keep showing the last numbers if there are any.
            failed = statistics == nil
        }
    }

    /// The app's version and build, with the server's build when it sends one.
    private func versions(server: String?) -> String {
        var text = "App version \(AppVersion.text)"
        if let server, !server.isEmpty { text += " · Server version \(server)" }
        return text
    }

    private func summary(of statistics: Statistics) -> String {
        guard let since = statistics.since else { return "The log is empty so far." }
        var text = "The log starts \(since). \(statistics.days) \(statistics.days == 1 ? "day" : "days") shown."
        if let lastRun = statistics.lastRun {
            text += " The server last added to it \(lastRun.formatted(.relative(presentation: .named)))."
        }
        return text
    }

    /// Publishers ranked by one count, each with a bar against the largest.
    @ViewBuilder
    private func counted(
        _ title: String, about: String,
        rows: [Statistics.Publisher], by count: KeyPath<Statistics.Publisher, Int>
    ) -> some View {
        let ranked = rows.filter { $0[keyPath: count] > 0 }
            .sorted { $0[keyPath: count] > $1[keyPath: count] }
        let most = Double(ranked.first?[keyPath: count] ?? 1)
        FoldingSection(title, about: about) {
            if ranked.isEmpty { Text("Nothing logged yet.").foregroundStyle(.secondary) }
            ForEach(ranked) { row in
                BarRow(name: row.publisher, value: "\(row[keyPath: count])",
                       share: Double(row[keyPath: count]) / most)
            }
        }
    }

    /// Publishers ranked by the share of seen headlines that were opened.
    @ViewBuilder
    private func openRate(_ rows: [Statistics.Publisher]) -> some View {
        let ranked = rows.filter { $0.seen > 0 }
            .sorted { ($0.openedShare, $0.seen) > ($1.openedShare, $1.seen) }
        FoldingSection("Open rate",
                       about: "Of the headlines seen from each publisher, the share that were opened. Most opened at the top.") {
            if ranked.isEmpty { Text("Nothing logged yet.").foregroundStyle(.secondary) }
            ForEach(ranked) { row in
                BarRow(name: row.publisher,
                       value: "\(row.viewed) of \(row.seen) · \(Int((row.openedShare * 100).rounded()))%",
                       share: row.openedShare)
            }
        }
    }

    /// Publishers ranked by the share of judged headlines that were rewritten.
    @ViewBuilder
    private func rewritten(_ rows: [Statistics.Publisher]) -> some View {
        let ranked = rows.filter { $0.judged > 0 }
            .sorted { ($0.rewrittenShare, $0.judged) > ($1.rewrittenShare, $1.judged) }
        FoldingSection("Headlines rewritten",
                       about: "Of the headlines AI judged, the share it rewrote. Most rewritten at the top, least at the bottom.") {
            if ranked.isEmpty { Text("Nothing logged yet.").foregroundStyle(.secondary) }
            ForEach(ranked) { row in
                BarRow(name: row.publisher,
                       value: "\(row.rewritten) of \(row.judged) · \(Int((row.rewrittenShare * 100).rounded()))%",
                       share: row.rewrittenShare)
            }
        }
    }
}

/// A section that folds away when its heading is tapped. Whether it is
/// open is remembered, by title, between visits.
private struct FoldingSection<Content: View>: View {
    private let title: String
    private let about: String
    private let content: Content
    @AppStorage private var isExpanded: Bool

    init(_ title: String, about: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.about = about
        self.content = content()
        _isExpanded = AppStorage(wrappedValue: true, "statistics.open.\(title)")
    }

    var body: some View {
        Section(isExpanded: $isExpanded) {
            // A folding section has no footer, so the explanation leads.
            Text(about)
                .font(.footnote)
                .foregroundStyle(.secondary)
            content
        } header: {
            Text(title)
        }
    }
}

private struct BarRow: View {
    let name: String
    let value: String
    let share: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(name)
                Spacer()
                Text(value).monospacedDigit().foregroundStyle(.secondary)
            }
            ProgressView(value: min(max(share, 0), 1))
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// The app's version and build number, for example "0.1 (24)". The build
/// number is set by `scripts/build-device.sh`; a build from Xcode has 1.
enum AppVersion {
    static let text: String = {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }()
}

/// The server's totals per publisher.
struct Statistics: Decodable {
    struct Publisher: Decodable, Identifiable {
        let publisher: String
        let loaded: Int
        let rewritten: Int
        let kept: Int
        let seen: Int
        let viewed: Int

        var id: String { publisher }
        /// Headlines the model judged, whichever way it decided.
        var judged: Int { rewritten + kept }
        var rewrittenShare: Double { judged == 0 ? 0 : Double(rewritten) / Double(judged) }
        /// An opened story counts every time and a seen headline once a
        /// device, so the share is capped at all of them.
        var openedShare: Double { seen == 0 ? 0 : min(Double(viewed) / Double(seen), 1) }
    }

    /// The first day with any log, as the server writes it (a UTC date).
    let since: String?
    let days: Int
    let lastRun: Date?
    /// The server's build number; absent from servers that were given none.
    let version: String?
    let publishers: [Publisher]

    static func fetch(from server: URL, days: Int?) async throws -> Statistics {
        var url = server.appending(path: "v1/stats")
        if let days { url.append(queryItems: [URLQueryItem(name: "days", value: "\(days)")]) }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601WithFractionalSeconds
        return try decoder.decode(Statistics.self, from: data)
    }
}
