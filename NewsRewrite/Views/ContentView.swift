import SwiftUI

/// Sections on the left, stories on the right. On iPhone the two collapse
/// into one stack that opens on the stories.
struct ContentView: View {
    @Environment(NewsStore.self) private var store
    @State private var selection: NewsSection? = .top
    @State private var preferredColumn = NavigationSplitViewColumn.detail

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $preferredColumn) {
            List(store.sections, selection: $selection) { section in
                Label(section.name, systemImage: section.symbol)
                    .tag(section)
            }
            .navigationTitle("News Rewrite")
        } detail: {
            StoryListView(section: selection ?? .top)
        }
    }
}
