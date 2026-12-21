import SwiftUI

/// Sections on the left, stories on the right. On iPhone the two collapse
/// into one stack that opens on the stories.
struct ContentView: View {
    @Environment(NewsStore.self) private var store
    /// What the right-hand side shows: a section's stories or the statistics.
    private enum Screen: Hashable {
        case section(NewsSection)
        case statistics
    }

    @State private var selection: Screen? = .section(.top)
    @State private var preferredColumn = NavigationSplitViewColumn.detail
    /// On iPad the section list starts closed, as on iPhone; the toolbar
    /// button opens it.
    @State private var columns = NavigationSplitViewVisibility.detailOnly
    @State private var showingFeedback = false
    /// The window's width class: compact on iPhone, regular on a full-width iPad.
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        NavigationSplitView(columnVisibility: $columns, preferredCompactColumn: $preferredColumn) {
            List(selection: $selection) {
                ForEach(store.sections) { section in
                    Label(section.name, systemImage: section.symbol)
                        .tag(Screen.section(section))
                }
                // The server keeps the log, so there is nothing to show without one.
                if ServerSource.configuredURL != nil {
                    Label("Statistics", systemImage: "chart.bar")
                        .tag(Screen.statistics)
                }
                // On iPhone the list can fill the screen, so the feedback button
                // and note follow the last row instead of floating over it.
                if sizeClass != .regular {
                    Section {
                        footer
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .selectionDisabled()
                    }
                }
            }
            .navigationTitle("News Rewrite")
            .safeAreaInset(edge: .bottom) {
                // On iPad the sidebar has room, so they stay at the bottom.
                if sizeClass == .regular {
                    footer
                        .padding(.horizontal)
                        .padding(.bottom, 8)
                }
            }
        } detail: {
            switch selection {
            case .statistics: StatisticsView()
            case .section(let section): StoryListView(section: section)
            case nil: StoryListView(section: .top)
            }
        }
        // Picking a section closes the list again, back to the stories.
        .onChange(of: selection) { columns = .detailOnly }
        .sheet(isPresented: $showingFeedback) {
            if let address = FeedbackView.address {
                FeedbackView(address: address)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            // Only builds that were given a feedback address offer the form.
            if FeedbackView.address != nil {
                Button("Give feedback", systemImage: "envelope") {
                    showingFeedback = true
                }
                .buttonStyle(.bordered)
            }
            AboutNote()
        }
    }
}

/// A short account of what the app does to headlines, with the privacy policy.
private struct AboutNote: View {
    @State private var showingPrivacy = false

    var body: some View {
        VStack(spacing: 4) {
            Text("""
                News Rewrite reads each article and, where a headline hides the point, \
                uses AI to rewrite it to say what the story reports. Rewritten headlines \
                are marked \(Image(systemName: "sparkles")) and show the publisher's \
                original beneath. AI can make mistakes, so open the story to check.
                """)
            .foregroundStyle(.secondary)
            Button("Privacy policy") { showingPrivacy = true }
                // Inside a list row a plain button would take the whole row's taps.
                .buttonStyle(.borderless)
        }
        .font(.caption2)
        .multilineTextAlignment(.center)
        .sheet(isPresented: $showingPrivacy) {
            PrivacyPolicyView()
        }
    }
}
