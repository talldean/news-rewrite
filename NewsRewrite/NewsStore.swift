import Foundation
import Observation
import os

/// The app's state: each section's stories and what was learned by reading them.
@MainActor
@Observable
final class NewsStore {
    let sections = NewsSection.all

    private(set) var stories: [NewsSection.ID: [Story]] = [:]
    private(set) var loadingSections: Set<NewsSection.ID> = []
    private(set) var failedSections: Set<NewsSection.ID> = []
    /// The story being read right now.
    private(set) var readingStoryID: Story.ID?
    private(set) var unavailableReason: String?

    /// What was learned about each story, keyed by story ID.
    private var results: [Story.ID: StoryResult]
    /// Stories still to read, in order. Replaced when the user changes section.
    private var queue: [Story] = []
    private var isWorking = false

    private let source: any NewsSource
    private let rewriter: any HeadlineRewriter
    private let loader = ArticleLoader()
    private let log = Logger(subsystem: "NewsRewrite", category: "NewsStore")

    /// How many stories per section to read. Each takes several seconds.
    private static let readLimit = 30
    private static let cacheLimit = 1500

    init(source: any NewsSource = GoogleNewsSource(), rewriter: any HeadlineRewriter = OnDeviceRewriter()) {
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
        results[story.id]
    }

    var isWorkingThroughQueue: Bool { isWorking }

    // MARK: Loading

    /// Fetches a section's stories and starts reading them. Reading for any
    /// other section is put aside so the section on screen comes first.
    func load(_ section: NewsSection, force: Bool = false) async {
        if force || stories[section.id] == nil, !loadingSections.contains(section.id) {
            loadingSections.insert(section.id)
            do {
                let fetched = try await source.stories(for: section)
                var seen = Set<Story.ID>()
                stories[section.id] = fetched.filter {
                    QualityPublishers.includes(host: $0.publisherHost) && seen.insert($0.id).inserted
                }
                failedSections.remove(section.id)
                log.info("\(section.id, privacy: .public): kept \(self.stories[section.id]?.count ?? 0) of \(fetched.count) stories")
            } catch {
                failedSections.insert(section.id)
                log.error("\(section.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
            loadingSections.remove(section.id)
        }
        prioritise(section)
    }

    private func prioritise(_ section: NewsSection) {
        queue = (stories[section.id] ?? [])
            .prefix(Self.readLimit)
            .filter { needsReading($0) }
        if !isWorking {
            Task { await workThroughQueue() }
        }
    }

    private func needsReading(_ story: Story) -> Bool {
        guard let result = results[story.id] else { return true }
        // Read again if the page was read but the rewriter wasn't available then.
        return result.wasRead && result.headline == nil && rewriter.unavailableReason == nil && !attempted.contains(story.id)
    }

    /// Stories tried this launch, so a failure isn't retried in a loop.
    private var attempted: Set<Story.ID> = []

    // MARK: Reading articles

    private func workThroughQueue() async {
        isWorking = true
        defer {
            isWorking = false
            readingStoryID = nil
            save()
        }
        var sinceSave = 0
        while !queue.isEmpty {
            let story = queue.removeFirst()
            readingStoryID = story.id
            attempted.insert(story.id)
            results[story.id] = await read(story)
            sinceSave += 1
            if sinceSave == 5 {
                save()
                sinceSave = 0
            }
        }
    }

    private func read(_ story: Story) async -> StoryResult {
        let page: PageReading
        do {
            page = try await loader.read(story.link)
        } catch {
            return StoryResult(headline: nil, paywall: .unsure, articleURL: nil, wasRead: false)
        }
        var result = StoryResult(headline: nil, paywall: PaywallDetector.classify(page), articleURL: page.url, wasRead: true)

        unavailableReason = rewriter.unavailableReason
        // Only rewrite from text that is clearly this story's article. A wrong
        // headline is far worse than an unchanged one.
        guard unavailableReason == nil,
              page.text.count >= 400,
              !PaywallDetector.isCutOff(page, paywall: result.paywall),
              ArticleMatch.isAbout(title: story.originalTitle, text: page.text) else {
            log.info("\(result.paywall.rawValue, privacy: .public) | \(story.originalTitle, privacy: .public) => (not rewritten: \(page.text.count) characters)")
            return result
        }
        do {
            let headline = try await rewriter.rewrite(title: story.originalTitle, articleText: page.text)
            // An empty or runaway answer is not a headline; keep the original.
            if !headline.isEmpty, headline.count <= 200 {
                result.headline = headline
            }
            log.info("\(result.paywall.rawValue, privacy: .public) | \(story.originalTitle, privacy: .public) => \(headline == story.originalTitle ? "(kept)" : headline, privacy: .public)")
        } catch {
            log.notice("Rewrite failed: \(String(describing: error), privacy: .public)")
        }
        return result
    }

    // MARK: Saving

    private static var cacheURL: URL {
        URL.cachesDirectory.appending(path: "results.json")
    }

    private func save() {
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
