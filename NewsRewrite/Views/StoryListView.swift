import SwiftUI

struct StoryListView: View {
    @Environment(NewsStore.self) private var store
    let section: NewsSection
    @State private var openURL: OpenURL?

    private struct OpenURL: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        let stories = store.stories[section.id] ?? []
        let isLoading = store.loadingSections.contains(section.id)
        List {
            if let reason = store.unavailableReason {
                Label(reason, systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(stories) { story in
                Button {
                    // Prefer the publisher's own address once it is known.
                    openURL = OpenURL(url: store.result(for: story)?.articleURL ?? story.link)
                } label: {
                    StoryRow(story: story, result: store.result(for: story), isBeingRead: store.readingStoryID == story.id)
                }
                .buttonStyle(.plain)
            }
        }
        .listStyle(.plain)
        .navigationTitle(section.name)
        .overlay {
            if stories.isEmpty {
                if isLoading {
                    ProgressView("Loading stories…")
                } else if store.failedSections.contains(section.id) {
                    ContentUnavailableView("Couldn't load stories", systemImage: "wifi.exclamationmark",
                                           description: Text("Check your connection, then pull down to try again."))
                } else {
                    ContentUnavailableView("No stories", systemImage: "newspaper",
                                           description: Text("Pull down to refresh."))
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if isLoading {
                    ProgressView()
                        .accessibilityLabel("Loading stories")
                } else {
                    Button("Refresh", systemImage: "arrow.clockwise") {
                        Task { await store.load(section, force: true) }
                    }
                }
            }
        }
        .refreshable {
            await store.load(section, force: true)
        }
        .task(id: section) {
            await store.load(section)
        }
        .sheet(item: $openURL) { item in
            SafariView(url: item.url)
                .ignoresSafeArea()
        }
    }
}

struct StoryRow: View {
    let story: Story
    let result: StoryResult?
    let isBeingRead: Bool

    /// The rewritten headline, when there is one and it differs from the original.
    private var rewritten: String? {
        guard let headline = result?.headline, headline != story.originalTitle else { return nil }
        return headline
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let rewritten {
                Text(rewritten)
                    .font(.headline)
                Text(story.originalTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Original headline: \(story.originalTitle)")
            } else {
                Text(story.originalTitle)
                    .font(.headline)
                    .foregroundStyle(result == nil ? .secondary : .primary)
            }
            HStack(spacing: 6) {
                Text(story.publisher)
                if let date = story.date {
                    Text(date, format: .relative(presentation: .named))
                }
                if isBeingRead {
                    ProgressView()
                        .controlSize(.mini)
                        .accessibilityLabel("Reading article")
                }
                Spacer(minLength: 0)
                PaywallBadge(result: result)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct PaywallBadge: View {
    let result: StoryResult?

    var body: some View {
        switch result {
        case let result? where !result.wasRead:
            Label("Couldn't read", systemImage: "exclamationmark.circle")
        case let result? where result.paywall == .paywalled:
            Label("Paywall", systemImage: "lock.fill")
                .foregroundStyle(.orange)
        case let result? where result.paywall == .unsure:
            Label("Paywall?", systemImage: "lock.open")
        default:
            EmptyView()
        }
    }
}
