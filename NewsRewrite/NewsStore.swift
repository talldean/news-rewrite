import Foundation
import Observation
import os

/// The app's state: each section's stories and what was learned by reading them.
///
/// Reading and rewriting are separate stages. Several articles are read at
/// once, each in its own hidden web view; their headlines are then rewritten
/// one at a time, because the on-device model handles one request at a time.
@MainActor
@Observable
final class NewsStore {
    let sections = NewsSection.all

    private(set) var stories: [NewsSection.ID: [Story]] = [:]
    private(set) var loadingSections: Set<NewsSection.ID> = []
    private(set) var failedSections: Set<NewsSection.ID> = []
    /// What the source said about a section, such as the server being out of reach.
    private(set) var notices: [NewsSection.ID: String] = [:]
    /// Sections whose headlines this device has to rewrite itself.
    private(set) var deviceRewriteSections: Set<NewsSection.ID> = []
    /// Sections whose source is fetching newer stories right now.
    private(set) var refreshingSections: Set<NewsSection.ID> = []
    private(set) var unavailableReason: String?

    /// What was learned about each story, keyed by story ID.
    private var results: [Story.ID: StoryResult]
    /// Stories whose articles are being read right now.
    private var reading: Set<Story.ID> = []
    /// Articles that have been read and are waiting for the model.
    private var awaitingRewrite: [RewriteJob] = []
    private var rewritingID: Story.ID?

    /// The stories whose rows are on screen.
    @ObservationIgnored private var visible: Set<Story.ID> = []
    @ObservationIgnored private var currentSection = NewsSection.top
    /// Stories tried this launch, so a failure isn't retried in a loop.
    @ObservationIgnored private var attempted: Set<Story.ID> = []
    /// Sections the source said it could bring up to date.
    @ObservationIgnored private var outOfDateSections: Set<NewsSection.ID> = []
    /// Each publisher's site, learned from the feeds, keyed by the publisher's name.
    @ObservationIgnored private var publisherHosts: [String: String] = [:]
    /// Web views not in use, kept so the next read starts at once.
    @ObservationIgnored private var idleLoaders: [ArticleLoader] = []
    @ObservationIgnored private var unsavedResults = 0
    /// The earliest moment the next page load may start.
    @ObservationIgnored private var nextReadSlot = ContinuousClock.now

    private let source: any NewsSource
    private let rewriter: any HeadlineRewriter
    private let log = Logger(subsystem: "NewsRewrite", category: "NewsStore")

    /// How many articles to read at once when nothing on screen is waiting.
    private static let backgroundReaders = 4
    private static let cacheLimit = 1500
    /// The gap between starting one page load and the next.
    private static let readSpacing: Duration = .milliseconds(500)

    private struct RewriteJob {
        let storyID: Story.ID
        let title: String
        let text: String
    }

    init(source: any NewsSource = ServerSource.preferred(), rewriter: any HeadlineRewriter = OnDeviceRewriter()) {
        self.source = source
        self.rewriter = rewriter
        if let data = try? Data(contentsOf: Self.cacheURL),
           let saved = try? JSONDecoder().decode([Story.ID: StoryResult].self, from: data) {
            results = saved
        } else {
            results = [:]
        }
        unavailableReason = rewriter.unavailableReason
    }

    // MARK: Reading state

    func result(for story: Story) -> StoryResult? {
        guard var result = results[story.id] else { return nil }
        // The paywall check is a guess; a publisher known to be free overrides it.
        if result.paywall != .free, result.wasRead {
            let host = result.shownPublisher == nil ? story.publisherHost : (result.articleURL?.host() ?? "")
            if FreePublishers.includes(host: host) { result.paywall = .free }
        }
        return result
    }

    /// True when the reader subscribes to the publisher whose article is shown.
    func isSubscribed(_ story: Story) -> Bool {
        Subscriptions.shared.includes(host: shownHost(of: story))
    }

    /// True when the story should be hidden as paywalled: the page was
    /// paywalled and the reader has no subscription to its publisher.
    func isLocked(_ story: Story) -> Bool {
        result(for: story)?.paywall == .paywalled && !isSubscribed(story)
    }

    /// The site of the article shown for a story, which is another
    /// publisher's when the listed one was swapped.
    private func shownHost(of story: Story) -> String {
        guard let result = results[story.id], result.shownPublisher != nil else { return story.publisherHost }
        return result.articleURL?.host() ?? ""
    }

    /// A publisher the reader could mark as subscribed.
    struct Publisher: Identifiable, Hashable {
        let name: String
        let host: String
        var id: String { host }
    }

    /// The publishers of loaded stories that look paywalled, and every
    /// publisher already marked as subscribed, by name.
    var paywallCandidates: [Publisher] {
        var names: [String: String] = [:]
        for story in stories.values.joined() {
            let host = Subscriptions.normalized(shownHost(of: story))
            guard !host.isEmpty, names[host] == nil else { continue }
            let verdict = result(for: story)?.paywall
            if verdict == .paywalled || verdict == .unsure || Subscriptions.shared.includes(host: host) {
                names[host] = results[story.id]?.shownPublisher ?? story.publisher
            }
        }
        // A subscribed publisher with no story loaded right now still shows.
        for host in Subscriptions.shared.hosts where names[host] == nil {
            names[host] = host
        }
        return names.map { Publisher(name: $1, host: $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// True while the story's article is being read or its headline rewritten.
    func isBusy(_ story: Story) -> Bool {
        reading.contains(story.id) || rewritingID == story.id || awaitingRewrite.contains { $0.storyID == story.id }
    }

    /// Called by the list as rows scroll on and off screen.
    func setVisible(_ story: Story, _ isVisible: Bool) {
        if isVisible {
            visible.insert(story.id)
        } else {
            visible.remove(story.id)
        }
        schedule()
    }

    // MARK: Loading

    /// Makes a section the one on screen, fetching its stories if needed.
    func load(_ section: NewsSection, force: Bool = false) async {
        currentSection = section
        if force || stories[section.id] == nil {
            // In a task of its own: SwiftUI cancels the calling view's task when
            // the screen is rebuilt, and a cancelled request would leave the
            // section marked as failed with nothing to retry it.
            await Task { await fetch(section) }.value
        }
        schedule()
        // Only sections the reader opens ask the source for newer stories.
        if outOfDateSections.remove(section.id) != nil {
            Task { await refresh(section) }
        }
    }

    private func fetch(_ section: NewsSection) async {
        guard !loadingSections.contains(section.id) else { return }
        loadingSections.insert(section.id)
        do {
            let listing = try await source.listing(for: section)
            apply(listing, to: section)
            if listing.isOutOfDate { outOfDateSections.insert(section.id) }
            failedSections.remove(section.id)
        } catch {
            failedSections.insert(section.id)
            log.error("\(section.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
        loadingSections.remove(section.id)
    }

    /// Asks the source to bring the section up to date, which can take a
    /// minute, and swaps the newer list in when it arrives.
    private func refresh(_ section: NewsSection) async {
        guard !refreshingSections.contains(section.id) else { return }
        refreshingSections.insert(section.id)
        if let listing = await source.refreshed(section) {
            apply(listing, to: section)
            schedule()
        }
        refreshingSections.remove(section.id)
    }

    private func apply(_ listing: Listing, to section: NewsSection) {
        let fetched = listing.stories
        notices[section.id] = listing.notice
        if listing.needsDeviceRewriter {
            deviceRewriteSections.insert(section.id)
        } else {
            deviceRewriteSections.remove(section.id)
        }
        // The server has read these already. Its answer replaces a local
        // one unless the phone got a headline where the server did not.
        for (id, result) in listing.results where result.headline != nil || results[id]?.headline == nil {
            results[id] = result
        }
        for story in fetched where !story.publisherHost.isEmpty {
            publisherHosts[story.publisher] = story.publisherHost
        }
        var seen = Set<Story.ID>()
        stories[section.id] = fetched
            .compactMap(representedByQualityPublisher)
            .filter { seen.insert($0.id).inserted }
        log.info("\(section.id, privacy: .public): kept \(self.stories[section.id]?.count ?? 0) of \(fetched.count) stories")
    }

    /// True when a publisher named in a story's other coverage is on the allowlist.
    private func isQuality(_ coverage: Coverage) -> Bool {
        QualityPublishers.includes(name: coverage.publisher)
            || publisherHosts[coverage.publisher].map(QualityPublishers.includes(host:)) == true
    }

    /// The story as told by a publisher on the allowlist: the lead publisher
    /// if it is on the list, otherwise the first listed publisher that also
    /// covered it. `nil` when no publisher on the list covered the story.
    /// The story keeps its place in the source's order either way.
    private func representedByQualityPublisher(_ story: Story) -> Story? {
        if QualityPublishers.includes(host: story.publisherHost) { return story }
        guard let chosen = story.alternates.first(where: isQuality) else { return nil }
        return Story(
            id: story.id,
            originalTitle: chosen.title,
            publisher: chosen.publisher,
            publisherHost: publisherHosts[chosen.publisher] ?? "",
            link: chosen.link,
            date: story.date,
            alternates: story.alternates.filter { $0 != chosen }
        )
    }

    // MARK: Scheduling

    private func needsReading(_ story: Story) -> Bool {
        guard !attempted.contains(story.id), !reading.contains(story.id) else { return false }
        guard let result = results[story.id] else { return true }
        // Read again if the page was read but its headline never reached the model.
        return result.wasRead && result.headline == nil && rewriter.unavailableReason == nil
    }

    /// Starts as many reads as the rules allow:
    /// - while any story on screen is unread, enough to read all of those at
    ///   once, plus one more for stories further down;
    /// - otherwise four at a time, working through the rest in the background.
    private func schedule() {
        let onScreen = (stories[currentSection.id] ?? []).filter { visible.contains($0.id) }
        let unread = onScreen.filter { reading.contains($0.id) || needsReading($0) }
        let limit = unread.isEmpty ? Self.backgroundReaders : unread.count + 1
        while reading.count < limit, let story = nextStory(onScreen: onScreen) {
            start(story)
        }
    }

    /// The next story to read: on screen first, then the rest of this
    /// section, then the other sections in order.
    private func nextStory(onScreen: [Story]) -> Story? {
        if let story = onScreen.first(where: needsReading) { return story }
        for section in [currentSection] + sections.filter({ $0 != currentSection }) {
            guard let list = stories[section.id] else {
                // Not fetched yet. Fetch it, then come back for its stories.
                if !loadingSections.contains(section.id), !failedSections.contains(section.id) {
                    Task {
                        await fetch(section)
                        schedule()
                    }
                    return nil
                }
                continue
            }
            if let story = list.first(where: needsReading) { return story }
        }
        return nil
    }

    private func start(_ story: Story) {
        reading.insert(story.id)
        attempted.insert(story.id)
        Task {
            let loader = idleLoaders.popLast() ?? ArticleLoader()
            let (result, job) = await read(story, with: loader)
            if idleLoaders.count < Self.backgroundReaders {
                idleLoaders.append(loader)
            } else {
                loader.discard()
            }
            results[story.id] = result
            reading.remove(story.id)
            if let job {
                awaitingRewrite.append(job)
                rewriteNext()
            }
            noteResult()
            schedule()
        }
    }

    // MARK: Reading articles

    /// Reads a story's article and returns what was learned, with a job for
    /// the model when the headline can safely be rewritten.
    private func read(_ story: Story, with loader: ArticleLoader) async -> (StoryResult, RewriteJob?) {
        let listed = await page(at: story.link, with: loader)
        if let listed {
            let paywall = PaywallDetector.classify(listed)
            // A paywalled page is kept when the reader subscribes to its publisher.
            if paywall != .paywalled || Subscriptions.shared.includes(host: story.publisherHost) {
                return outcome(for: story, page: listed, paywall: paywall, title: story.originalTitle)
            }
        }

        // The listed article is paywalled or unreadable. Prefer another
        // publisher's free article on the same story, and show that instead.
        for coverage in story.alternates.filter(isQuality).prefix(3) {
            guard let page = await page(at: coverage.link, with: loader),
                  let host = page.url.host(), QualityPublishers.includes(host: host),
                  PaywallDetector.classify(page) == .free,
                  ArticleMatch.isAbout(title: coverage.title, text: page.text) else { continue }
            log.info("\(story.publisher, privacy: .public) => \(coverage.publisher, privacy: .public) for: \(story.originalTitle, privacy: .public)")
            var (result, job) = outcome(for: story, page: page, paywall: .free, title: coverage.title)
            result.shownTitle = coverage.title
            result.shownPublisher = coverage.publisher
            return (result, job)
        }

        // Only this publisher has the story (or nobody else has it free): keep it.
        if let listed {
            return outcome(for: story, page: listed, paywall: .paywalled, title: story.originalTitle)
        }
        return (StoryResult(headline: nil, paywall: .unsure, articleURL: nil, wasRead: false), nil)
    }

    /// Reads one page, trying a second time if the aggregator's redirect stalls.
    /// That happens now and then when several redirects are opened at once.
    private func page(at url: URL, with loader: ArticleLoader) async -> PageReading? {
        for _ in 1...2 {
            // Opening many aggregator redirects in the same instant makes
            // them stall, so each one starts a little after the last.
            let slot = max(ContinuousClock.now, nextReadSlot)
            nextReadSlot = slot + Self.readSpacing
            try? await Task.sleep(until: slot)
            do {
                return try await loader.read(url)
            } catch ArticleLoaderError.redirectNotFollowed {
                continue
            } catch {
                return nil
            }
        }
        return nil
    }

    private func outcome(for story: Story, page: PageReading, paywall: Paywall, title: String) -> (StoryResult, RewriteJob?) {
        let result = StoryResult(headline: nil, paywall: paywall, articleURL: page.url, wasRead: true, imageURL: page.imageURL)
        unavailableReason = rewriter.unavailableReason
        // Only rewrite from text that is clearly this story's article. A wrong
        // headline is far worse than an unchanged one.
        guard unavailableReason == nil,
              page.text.count >= 400,
              !PaywallDetector.isCutOff(page, paywall: paywall),
              ArticleMatch.isAbout(title: title, text: page.text) else {
            log.info("\(paywall.rawValue, privacy: .public) | \(title, privacy: .public) => (not rewritten: \(page.text.count) characters)")
            return (result, nil)
        }
        return (result, RewriteJob(storyID: story.id, title: title, text: page.text))
    }

    // MARK: Rewriting headlines

    /// Hands the model its next headline, taking stories on screen first.
    private func rewriteNext() {
        guard rewritingID == nil, !awaitingRewrite.isEmpty else { return }
        let index = awaitingRewrite.firstIndex { visible.contains($0.storyID) } ?? 0
        let job = awaitingRewrite.remove(at: index)
        rewritingID = job.storyID
        Task {
            do {
                let headline = try await rewriter.rewrite(title: job.title, articleText: job.text)
                // An empty or runaway answer is not a headline; keep the original.
                if !headline.isEmpty, headline.count <= 200 {
                    results[job.storyID]?.headline = headline
                }
                log.info("\(job.title, privacy: .public) => \(headline == job.title ? "(kept)" : headline, privacy: .public)")
            } catch {
                log.notice("Rewrite failed: \(String(describing: error), privacy: .public)")
            }
            rewritingID = nil
            noteResult()
            rewriteNext()
        }
    }

    // MARK: Saving

    private static var cacheURL: URL {
        URL.cachesDirectory.appending(path: "results.json")
    }

    /// Saves every few results, and whenever the work runs out.
    private func noteResult() {
        unsavedResults += 1
        let isIdle = reading.isEmpty && awaitingRewrite.isEmpty && rewritingID == nil
        if unsavedResults >= 8 || isIdle {
            save()
        }
    }

    private func save() {
        unsavedResults = 0
        // Once the cache is large, keep only results for stories still in the feeds.
        if results.count > Self.cacheLimit {
            let current = Set(stories.values.joined().map(\.id))
            results = results.filter { current.contains($0.key) }
        }
        if let data = try? JSONEncoder().encode(results) {
            try? data.write(to: Self.cacheURL, options: .atomic)
        }
    }
}
