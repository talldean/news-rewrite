import SwiftUI

/// A short form whose Send button opens the user's mail app with the
/// message addressed and ready to send. Nothing is sent without them.
struct FeedbackView: View {
    /// Where feedback is sent. Set at build time by `FEEDBACK_EMAIL` (see
    /// `Config/Shared.xcconfig`); `nil` when the build has no address.
    static let address: String? = {
        let value = Bundle.main.object(forInfoDictionaryKey: "FeedbackEmail") as? String
        return value.flatMap { $0.contains("@") ? $0 : nil }
    }()

    /// The address the form sends to.
    let address: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var message = ""
    @State private var showingNoMail = false
    @FocusState private var isEditing: Bool

    private var trimmed: String {
        message.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The app and system versions, so a report can be matched to a build.
    private var versionLine: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "News Rewrite \(version) (\(build)), \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
    }

    private var mailURL: URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        components.queryItems = [
            URLQueryItem(name: "subject", value: "News Rewrite feedback"),
            URLQueryItem(name: "body", value: "\(trimmed)\n\n\(versionLine)"),
        ]
        return components.url
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $message)
                        .frame(minHeight: 180)
                        .focused($isEditing)
                        .accessibilityLabel("Your feedback")
                } header: {
                    Text("What's working, and what isn't?")
                } footer: {
                    Text("Send opens your mail app with this message addressed to \(address). Your app version is added so problems can be traced.")
                }
            }
            .navigationTitle("Give feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { send() }
                        .disabled(trimmed.isEmpty)
                }
            }
            .alert("No mail app is set up", isPresented: $showingNoMail) {
                Button("Copy message") {
                    UIPasteboard.general.string = trimmed
                }
                Button("OK", role: .cancel) {}
            } message: {
                Text("You can email your feedback to \(address).")
            }
            .onAppear { isEditing = true }
        }
    }

    private func send() {
        guard let mailURL else { return }
        openURL(mailURL) { accepted in
            if accepted {
                dismiss()
            } else {
                showingNoMail = true
            }
        }
    }
}
