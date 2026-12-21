import SwiftUI

struct StoryListView: View {
    @Environment(NewsStore.self) private var store
    let section: NewsSection
    @State private var openURL: OpenURL?
    @State private var showingOptions = false
    @State private var showingSubscriptions = false
    /// Set by tapping the "hidden" line. Lasts until the reader leaves the
    /// section; the Hide paywalled setting itself is not changed.
    @State private var showingHidden = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("showThumbnails") private var showThumbnails = true
    @AppStorage("hidePaywalled") private var hidePaywalled = true

    private struct OpenURL: Identifiable {
        let url: URL
        var id: URL { url }
    }

    /// One row of the list: a story, and the other publishers reporting it.
    private struct Entry: Identifiable {
        let story: Story
        var also: [Story] = []
        var id: String { story.id }
    }

    /// One entry for each story. Stories the server marked as the same event
    /// share an entry: it shows the first that is not locked, with the rest
    /// as `also`. With `hide`, locked stories are left out of `also`, and a
    /// story whose every report is locked goes to `locked`.
    private func arrange(_ stories: [Story], hide: Bool) -> (shown: [Entry], locked: [Entry]) {
        var sets: [String: [Story]] = [:]
        var order: [String] = []
        for story in stories {
            let key = story.group ?? story.id
            if sets[key] == nil { order.append(key) }
            sets[key, default: []].append(story)
        }
        var shown: [Entry] = []
        var locked: [Entry] = []
        for key in order {
            let members = sets[key] ?? []
            let open = members.filter { !store.isLocked($0) }
            guard let story = open.first ?? members.first else { continue }
            if hide && open.isEmpty {
                locked.append(Entry(story: story, also: Array(members.dropFirst())))
            } else {
                shown.append(Entry(story: story, also: (hide ? open : members).filter { $0.id != story.id }))
            }
        }
        return (shown, locked)
    }

    private func open(_ story: Story) {
        // Prefer the publisher's own address once it is known.
        openURL = OpenURL(url: store.result(for: story)?.articleURL ?? story.link)
        ServerSource.reportOpened(story, in: section)
    }

    @ViewBuilder
    private func row(for entry: Entry) -> some View {
        if entry.also.isEmpty {
            row(for: entry.story)
        } else {
            // The other publishers sit under the words, beside the picture, so
            // the row is no taller than one without them.
            HStack(alignment: .top, spacing: 12) {
              VStack(alignment: .leading, spacing: 0) {
                row(for: entry.story, showsThumbnail: false)
                // As a menu: there can be many.
                Menu {
                    ForEach(entry.also) { other in
                        Button(other.publisher) { open(other) }
                    }
                } label: {
                    Text("Also: \(entry.also.map(\.publisher).formatted(.list(type: .and, width: .narrow)))")
                        .font(.caption2)
                        .lineLimit(1)
                        .foregroundStyle(.tint)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .accessibilityHint("Opens the same story from another publisher")
              }
              if showThumbnails {
                  Button {
                      open(entry.story)
                  } label: {
                      Thumbnail(url: store.result(for: entry.story)?.imageURL)
                          .opacity(SeenReporter.shared.wasSeenEarlier(entry.story) ? 0.5 : 1)
                  }
                  .buttonStyle(.plain)
                  .padding(.vertical, 4)
              }
            }
        }
    }

    private func row(for story: Story, showsThumbnail: Bool? = nil) -> some View {
        Button {
            open(story)
        } label: {
            StoryRow(story: story, result: store.result(for: story), isSubscribed: store.isSubscribed(story),
                     isBeingRead: store.isBusy(story), showsThumbnail: showsThumbnail ?? showThumbnails)
                // Headlines from an earlier visit step back, so new ones stand out.
                .opacity(SeenReporter.shared.wasSeenEarlier(story) ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        // Tell the store which stories are on screen, so it reads those first.
        .onAppear {
            store.setVisible(story, true)
            SeenReporter.shared.note(story, in: section)
        }
        .onDisappear { store.setVisible(story, false) }
    }

    var body: some View {
        let all = store.stories[section.id] ?? []
        let (stories, locked) = arrange(all, hide: hidePaywalled)
        let paywalledCount = locked.count
        // Shown below the rest once the reader taps the "hidden" line.
        let paywalled = showingHidden ? locked : []
        let hiddenCount = locked.count
        let isLoading = store.loadingSections.contains(section.id)
        List {
            if store.refreshingSections.contains(section.id) {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Checking for newer stories…")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            if let notice = store.notices[section.id] {
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            // Only matters when this device does the rewriting; the server's
            // headlines do not depend on it.
            if let reason = store.unavailableReason, store.deviceRewriteSections.contains(section.id) {
                Label(reason, systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(stories) { row(for: $0) }
            if paywalledCount > 0 {
                Button {
                    withAnimation { showingHidden.toggle() }
                } label: {
                    Text(showingHidden
                         ? "^[\(paywalledCount) paywalled story](inflect: true). Tap to hide."
                         : "^[\(paywalledCount) paywalled story](inflect: true) hidden. Tap to show.")
                        .font(.footnote)
                        .foregroundStyle(.tint)
                        .frame(maxWidth: .infinity)
                }
                .listRowSeparator(.hidden)
            }
            ForEach(paywalled) { row(for: $0) }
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
                } else if hiddenCount == 0 {
                    ContentUnavailableView("No stories", systemImage: "newspaper",
                                           description: Text("Pull down to refresh."))
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("View options", systemImage: "slider.horizontal.3") {
                    showingOptions = true
                }
                .popover(isPresented: $showingOptions) {
                    VStack(spacing: 16) {
                        Toggle("Thumbnails", isOn: $showThumbnails)
                        Toggle("Hide paywalled", isOn: $hidePaywalled)
                        Button {
                            showingSubscriptions = true
                        } label: {
                            HStack {
                                Text("My subscriptions")
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                    .padding(20)
                    .frame(width: 260)
                    .presentationCompactAdaptation(.popover)
                    // Opened over the options, which are still there on return.
                    .sheet(isPresented: $showingSubscriptions) {
                        SubscriptionsView()
                            .environment(store)
                    }
                }
            }
        }
        .refreshable {
            await store.load(section, force: true)
        }
        .task(id: section) {
            showingHidden = false
            await store.load(section)
        }
        // On an iPad a sheet is a small card, so the article takes the whole screen there.
        .sheet(item: sizeClass == .regular ? .constant(nil) : $openURL) { item in
            SafariView(url: item.url)
                .ignoresSafeArea()
        }
        .fullScreenCover(item: sizeClass == .regular ? $openURL : .constant(nil)) { item in
            SafariView(url: item.url)
                .ignoresSafeArea()
        }
    }
}

struct StoryRow: View {
    let story: Story
    let result: StoryResult?
    let isSubscribed: Bool
    let isBeingRead: Bool
    let showsThumbnail: Bool

    /// The published headline of the article being shown, which may be
    /// another publisher's when the listed one was paywalled.
    private var published: String {
        result?.shownTitle ?? story.originalTitle
    }

    /// The rewritten headline, when there is one and it differs from the published one.
    private var rewritten: String? {
        guard let headline = result?.headline, headline != published else { return nil }
        return headline
    }

    private var source: String {
        if let shown = result?.shownPublisher {
            "\(shown), instead of \(story.publisher)"
        } else {
            story.publisher
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let rewritten {
                    Text(rewritten)
                        .font(.headline)
                    // Says plainly that the headline above is not the publisher's.
                    Text("\(Image(systemName: "sparkles")) \(published)")
                        .font(.caption2)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Rewritten by AI. Original headline: \(published)")
                } else {
                    Text(published)
                        .font(.headline)
                        .foregroundStyle(result == nil ? .secondary : .primary)
                }
                HStack(spacing: 6) {
                    Text(source)
                        .lineLimit(1)
                    if let date = story.date {
                        Text(date, format: .relative(presentation: .named))
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                    if isBeingRead {
                        ProgressView()
                            .controlSize(.mini)
                            .accessibilityLabel("Reading article")
                    }
                    Spacer(minLength: 0)
                    PaywallBadge(result: result, isSubscribed: isSubscribed)
                        // The mark keeps its one line; the publisher's name gives way.
                        .lineLimit(1)
                        .fixedSize()
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            if showsThumbnail {
                Thumbnail(url: result?.imageURL)
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// The article's lead picture, or a grey tile until one is known.
struct Thumbnail: View {
    let url: URL?

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: "photo")
                            .foregroundStyle(.tertiary)
                    }
            }
        }
        .frame(width: 76, height: 76)
        .clipShape(.rect(cornerRadius: 10))
        .accessibilityHidden(true)
    }
}

struct PaywallBadge: View {
    let result: StoryResult?
    let isSubscribed: Bool
    @State private var showingWhy = false

    /// An icon and its words on one line, read out as one element.
    private func mark(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: systemImage)
            Text(title)
        }
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        switch result {
        case let result? where !result.wasRead:
            Label("Couldn't read", systemImage: "exclamationmark.circle")
        case let result? where result.paywall != .free && isSubscribed:
            mark("Subscribed", systemImage: "person.crop.circle.badge.checkmark")
        case let result? where result.paywall == .paywalled:
            // Icon only; the title stays for VoiceOver.
            Label("Paywall", systemImage: "lock.fill")
                .labelStyle(.iconOnly)
                .foregroundStyle(.orange)
        case let result? where result.paywall == .unsure:
            // Its own tap, so asking why does not open the story.
            mark("May be paywalled", systemImage: "lock.open")
                .contentShape(Rectangle())
                .onTapGesture { showingWhy = true }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Explains why")
                .popover(isPresented: $showingWhy) {
                    Text("The article was short, or the page mentioned subscribing, but nothing proved a paywall. It may open normally.")
                        .font(.footnote)
                        .foregroundStyle(.primary)
                        // The mark's one-line limit must not reach its explanation.
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(16)
                        .frame(width: 280)
                        .presentationCompactAdaptation(.popover)
                }
        default:
            EmptyView()
        }
    }
}
