# News Rewrite

Rewrite today's headlines to remove clickbait.

An iPhone and iPad news aggregator. It reads each article in the background and, where the published headline conceals the point, rewrites the headline to state it. It also flags articles that are behind a paywall.

**Status:** early. The pipeline works end to end; the quality of the rewrites is still being tuned.

## How it works

1. **Fetch.** The app reads Google News' public RSS feeds (top stories and topic sections) for the device's region and language.
2. **Filter.** Only stories from a fixed list of established publishers are kept (`QualityPublishers.swift`).
3. **Read.** Each article is opened in a hidden web view, which follows the aggregator's redirect to the publisher and extracts the article text. No cookies are kept, and images, video and fonts are not downloaded.
4. **Check for a paywall.** The page's own metadata, subscription wording and the amount of readable text decide between Free, Paywall and "Paywall?" (unsure).
5. **Rewrite.** Apple's on-device language model (the Foundation Models framework) reads the article, decides whether the published headline already states the main point, and writes a plain one if it doesn't.
6. **Show.** The rewritten headline appears with the original in small type beneath it. Tapping a story opens the publisher's own page.

Out of the box everything runs on the device: no server, no account and no API key.

## Optional server

Reading and rewriting on the phone takes several seconds a story. The Cloudflare Worker in `server/` does the same work ahead of time, from publishers' own RSS feeds, with Claude Haiku writing the headlines, and serves one small file per section. When a build names a server (`NEWS_SERVER_URL`, see `Config/Shared.xcconfig`), the app shows its results at once and only reads on the phone what the server could not. If the server cannot be reached, the app falls back to the steps above. See `server/README.md`.

## Other features

- **Another source for paywalled stories.** When the listed article is paywalled or unreadable and another established publisher covers the same story for free, that article is shown instead, labelled "X, instead of Y". Paywalls are never bypassed.
- **View options** (top right): thumbnails on or off, and hide paywalled stories.
- **Pull down to refresh.**
- **Give feedback**, by email, when a build supplies an address (`FEEDBACK_EMAIL`).

## Rules the app follows

- A rewrite may only use facts from the article. If the extracted text doesn't look like the article the headline belongs to, or a paywall cut it off, the headline is left as published.
- A headline that already states the main point is left exactly as published.
- If the model fails or refuses, the original headline is shown.

## Requirements

- Xcode 27 or later.
- iOS or iPadOS 26 or later.
- For rewriting: a device that supports Apple Intelligence, with it switched on. Without it the app still lists stories and flags paywalls.

## Building

Open `NewsRewrite.xcodeproj` in Xcode, choose an iPhone or iPad simulator, and press Run. To run on your own device, select the NewsRewrite target, open Signing & Capabilities, and choose your team.

## Tests

Press Command-U in Xcode to run the unit tests in `NewsRewriteTests/`. They cover the feed parser, the paywall rules, and the check that an article matches its headline. The server has its own tests of the same rules: `npm test` in `server/`.

## Layout

| Path | What it is |
| --- | --- |
| `NewsRewrite/Sources/NewsSource.swift` | The protocol every headline source implements |
| `NewsRewrite/Sources/GoogleNewsSource.swift` | Google News RSS |
| `NewsRewrite/Sources/ServerSource.swift` | The optional server, with Google News as its fallback |
| `NewsRewrite/Sources/FeedParser.swift` | RSS and Atom parsing, shared by all feed sources |
| `NewsRewrite/QualityPublishers.swift` | The publisher allowlist |
| `NewsRewrite/FreePublishers.swift` | Publishers never flagged as paywalled |
| `NewsRewrite/ArticleLoader.swift` | The hidden web view that reads articles |
| `NewsRewrite/PaywallDetector.swift` | Paywall classification, and the check that text matches its headline |
| `NewsRewrite/HeadlineRewriter.swift` | The rewriter protocol and the on-device implementation |
| `NewsRewrite/NewsStore.swift` | Fetching, the reading queue, caching and app state |
| `NewsRewrite/Views/` | SwiftUI screens |
| `Config/` | Build settings; private values come from a file outside this repo |
| `server/` | The optional Cloudflare Worker |

To add a source (another aggregator, or a publisher's own feed), write a type that conforms to `NewsSource`. To change how headlines are rewritten, write one that conforms to `HeadlineRewriter`.

## Known limits

- Without the server, articles are read only while the app is open, a few at a time, a few seconds each.
- Paywall flags are best effort. The app visits as a new reader, so a metered paywall can look free.
- Some publishers block automated reading; those stories show "Couldn't read".
