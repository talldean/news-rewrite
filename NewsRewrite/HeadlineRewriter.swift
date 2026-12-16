import Foundation
import FoundationModels

/// Something that can read an article and write a headline stating its main point.
///
/// The app talks only to this protocol, so the on-device model can be swapped
/// for another implementation (a server, for example) without touching the rest.
protocol HeadlineRewriter: Sendable {
    /// `nil` when the rewriter is ready; otherwise a sentence for the user saying why not.
    var unavailableReason: String? { get }

    /// Returns the rewritten headline, or the original unchanged if it already states the main point.
    func rewrite(title: String, articleText: String) async throws -> String
}

/// Rewrites headlines with Apple's on-device language model.
struct OnDeviceRewriter: HeadlineRewriter {
    /// The on-device model has a small context window, so only the start of
    /// the article is sent. News articles put the main point first.
    private static let articleLimit = 6000

    // News is full of violence and disaster, and this app only transforms text
    // the publisher already wrote, so use the guardrails meant for that job.
    private var model: SystemLanguageModel {
        SystemLanguageModel(guardrails: .permissiveContentTransformations)
    }

    static let instructions = """
        You are a news editor who removes clickbait. You are given a published headline \
        and the start of its article.

        First work out the main point: the single most important thing the article reports.

        Then judge the published headline. It is clear only if a reader learns that main \
        point from the headline alone and has no need to open the article to find out what \
        it refers to. It is not clear if it:
        - points at something without naming it ("these markets", "this state", "one thing", \
        "here's why", "what we know", "what to know")
        - asks a question the article answers
        - names a topic without saying what happened ("Republicans' newest problem: Texas")
        - leads with a quotation instead of the news
        - withholds the key name, number or outcome, or exaggerates.

        Then write a headline that states the main point:
        - Use only facts stated in the article. Never add or guess details.
        - Say who did what. Do not use a quotation as the headline.
        - Keep names, places and numbers exactly as the article gives them.
        - If the published headline teases something, the new headline must say what it is.
        - Keep names, places and numbers exactly as the article gives them.
        - Neutral tone, sentence case, at most 18 words, no final full stop.

        Reply in exactly this form, three lines and nothing else:
        MAIN POINT: one sentence
        CLEAR: yes or no
        HEADLINE: the headline
        """

    var unavailableReason: String? {
        switch model.availability {
        case .available:
            nil
        case .unavailable(.deviceNotEligible):
            "This device doesn't support Apple Intelligence, so headlines are shown as published."
        case .unavailable(.appleIntelligenceNotEnabled):
            "Turn on Apple Intelligence in Settings to rewrite headlines."
        case .unavailable(.modelNotReady):
            "The on-device model is still downloading. Headlines will be rewritten once it's ready."
        case .unavailable:
            "The on-device model isn't available right now, so headlines are shown as published."
        }
    }

    func rewrite(title: String, articleText: String) async throws -> String {
        // A fresh session per article keeps one story's details out of the next.
        let session = LanguageModelSession(model: model, instructions: Self.instructions)
        let prompt = """
            Published headline: \(title)

            Article:
            \(articleText.prefix(Self.articleLimit))
            """
        // Plain text, not guided generation: the permissive guardrails only
        // apply to text answers, and without them most hard news is refused.
        let response = try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.2))
        let answer = response.content
        // A headline that already does its job is left exactly as published.
        if Self.field("CLEAR", in: answer)?.lowercased().hasPrefix("yes") == true {
            return title
        }
        guard let headline = Self.field("HEADLINE", in: answer) else {
            throw RewriteError.unexpectedAnswer
        }
        return Self.clean(headline)
    }

    enum RewriteError: Error {
        case unexpectedAnswer
    }

    /// The text after `NAME:` on the line of the answer that starts with it.
    static func field(_ name: String, in answer: String) -> String? {
        for line in answer.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "*-")))
            if line.uppercased().hasPrefix(name + ":") {
                return line.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    /// Strips the wrapping the model sometimes adds despite the instructions.
    static func clean(_ output: String) -> String {
        var line = output.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        if line.lowercased().hasPrefix("headline:") {
            line = String(line.dropFirst("headline:".count))
        }
        line = line.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\"“”*")))
        if line.hasSuffix(".") { line.removeLast() }
        return line
    }
}
