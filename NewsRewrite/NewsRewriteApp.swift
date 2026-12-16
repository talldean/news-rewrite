import SwiftUI

@main
struct NewsRewriteApp: App {
    @State private var store = NewsStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
        }
    }
}
