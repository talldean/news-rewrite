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
                // Only builds that were given a feedback address offer the form.
                if FeedbackView.address != nil {
                    Button("Give feedback", systemImage: "envelope") {
                        showingFeedback = true
                    }
                    .buttonStyle(.bordered)
                    .padding(.bottom, 8)
                }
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
