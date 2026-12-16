import SwiftUI

/// Sections on the left, stories on the right. On iPhone the two collapse
/// into one stack that opens on the stories.
struct ContentView: View {
    @Environment(NewsStore.self) private var store
    @State private var selection: NewsSection? = .top
    @State private var preferredColumn = NavigationSplitViewColumn.detail
    @State private var showingFeedback = false

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $preferredColumn) {
            List(store.sections, selection: $selection) { section in
                Label(section.name, systemImage: section.symbol)
                    .tag(section)
            }
            .navigationTitle("News Rewrite")
            .safeAreaInset(edge: .bottom) {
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
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
        } detail: {
            StoryListView(section: selection ?? .top)
        }
        .sheet(isPresented: $showingFeedback) {
            if let address = FeedbackView.address {
                FeedbackView(address: address)
            }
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
        }
        .font(.caption2)
        .multilineTextAlignment(.center)
        .sheet(isPresented: $showingPrivacy) {
            PrivacyPolicyView()
        }
    }
}
