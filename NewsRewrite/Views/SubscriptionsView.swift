import SwiftUI

/// Where the reader marks the publishers they pay for.
struct SubscriptionsView: View {
    @Environment(NewsStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let publishers = store.paywallCandidates
        NavigationStack {
            List {
                Section {
                    ForEach(publishers) { publisher in
                        Toggle(publisher.name, isOn: Binding(
                            get: { Subscriptions.shared.includes(host: publisher.host) },
                            set: { Subscriptions.shared.set($0, host: publisher.host) }
                        ))
                    }
                    if publishers.isEmpty {
                        Text("No paywalled publishers in the current stories.")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("""
                    Publishers appear here when one of their stories looks paywalled. Stories from the ones you \
                    turn on are shown even when Hide paywalled is on. Sign in once by opening one of their \
                    stories. Headlines are still rewritten from what any reader can see. This list stays on \
                    this device.
                    """)
                }
            }
            .navigationTitle("My subscriptions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
