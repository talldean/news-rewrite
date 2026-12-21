import Foundation
import Testing
@testable import NewsRewrite

struct PaywallDetectorTests {
    private static let short = String(repeating: "a", count: 1199)
    private static let full = String(repeating: "a", count: 1200)

    private func page(_ text: String, declaredFree: Bool? = nil, wording: Bool = false,
                      element: Bool = false) -> PageReading {
        PageReading(url: URL(string: "https://example.com/story")!, text: text, declaredFree: declaredFree,
                    hasWallWording: wording, hasWallElement: element, image: nil)
    }

    @Test func aFullArticleWithNoSignalsIsFree() {
        #expect(PaywallDetector.classify(page(Self.full)) == .free)
    }

    @Test func aShortArticleWithNoSignalsIsUnsure() {
        #expect(PaywallDetector.classify(page(Self.short)) == .unsure)
        #expect(PaywallDetector.classify(page("")) == .unsure)
    }

    @Test func thePublishersOwnDeclarationOfAPaywallWins() {
        #expect(PaywallDetector.classify(page(Self.full, declaredFree: false)) == .paywalled)
        #expect(PaywallDetector.classify(page(Self.short, declaredFree: false)) == .paywalled)
    }

    @Test func declaredFreeIsFreeEvenWhenShort() {
        #expect(PaywallDetector.classify(page(Self.short, declaredFree: true)) == .free)
    }

    @Test func subscribeWordingOnAShortArticleIsAPaywall() {
        #expect(PaywallDetector.classify(page(Self.short, wording: true)) == .paywalled)
    }

    @Test func subscribeWordingOnAFullArticleIsUnsure() {
        #expect(PaywallDetector.classify(page(Self.full, wording: true)) == .unsure)
        // Wording outranks the publisher saying the article is free.
        #expect(PaywallDetector.classify(page(Self.full, declaredFree: true, wording: true)) == .unsure)
    }

    @Test func aPaywallElementCountsOnlyOnAShortArticle() {
        #expect(PaywallDetector.classify(page(Self.short, element: true)) == .paywalled)
        #expect(PaywallDetector.classify(page(Self.full, element: true)) == .free)
        #expect(PaywallDetector.classify(page(Self.short, declaredFree: true, element: true)) == .paywalled)
    }

    @Test func cutOffNeedsAPaywallAndLittleText() {
        let little = page(String(repeating: "a", count: 2399))
        let enough = page(String(repeating: "a", count: 2400))
        #expect(PaywallDetector.isCutOff(little, paywall: .paywalled))
        #expect(!PaywallDetector.isCutOff(enough, paywall: .paywalled))
        #expect(!PaywallDetector.isCutOff(little, paywall: .unsure))
        #expect(!PaywallDetector.isCutOff(little, paywall: .free))
    }
}

struct ArticleMatchTests {
    @Test func matchesAnArticleThatUsesTheHeadlinesWords() {
        let text = "The city council voted on Tuesday to approve a new bridge across the river."
        #expect(ArticleMatch.isAbout(title: "Council approves new bridge", text: text))
    }

    @Test func rejectsAPageAboutSomethingElse() {
        let text = "Subscribe today for unlimited access. Other stories: markets fall, storm warning issued."
        #expect(!ArticleMatch.isAbout(title: "Council approves new bridge", text: text))
    }

    @Test func ignoresCaseAndPunctuation() {
        #expect(ArticleMatch.isAbout(title: "BRIDGE: Council's plan", text: "the council has a bridge plan"))
    }

    @Test func aHeadlineWithNoDistinctiveWordsAlwaysMatches() {
        // Every word is short or common, so there is nothing to check.
        #expect(ArticleMatch.isAbout(title: "What they said", text: "unrelated"))
        #expect(ArticleMatch.isAbout(title: "", text: ""))
    }

    @Test func oneDistinctiveWordMustAppear() {
        #expect(ArticleMatch.isAbout(title: "Earthquake", text: "An earthquake struck at dawn."))
        #expect(!ArticleMatch.isAbout(title: "Earthquake", text: "A storm struck at dawn."))
    }

    @Test func halfOfTheWordsMustAppear() {
        // Four distinctive words: council, approves, bridge, river.
        #expect(ArticleMatch.isAbout(title: "Council approves bridge river", text: "council bridge"))
        #expect(!ArticleMatch.isAbout(title: "Council approves bridge river", text: "council only"))
    }
}
