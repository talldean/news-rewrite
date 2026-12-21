# News Rewrite server

A Cloudflare Worker that does the slow work ahead of time, so the app opens
with finished headlines.

Every two hours through the day, and every six overnight, it makes ten runs, two minutes apart, one per section (Top
stories gets two). Each run:

1. reads the section's publisher RSS feeds (`src/feeds.js`),
2. reads up to 18 articles it has not seen, and judges whether each is paywalled (`src/article.js`),
3. asks Claude Haiku to rewrite each headline so it states the main point (`src/rewrite.js`),
4. stores the section as one JSON value in Workers KV, stamped with the time of the check.

The app fetches `GET /v1/sections/<ID>` (`TOP`, `WORLD`, `NATION`, `BUSINESS`,
`TECHNOLOGY`, `SCIENCE`, `HEALTH`, `SPORTS`, `ENTERTAINMENT`).

`GET /` serves a web version of the app (`src/page.html`): one page with no
build step that reads the same addresses. It asks search engines not to index it.
"My subscriptions" in its header marks publishers the reader pays for, so their
stories are not hidden as paywalled. That list stays in the browser; the server
never receives it and reads every article as an anonymous reader.

Stories from different publishers that report the same event share a `group`
value in the section JSON. The app and the page show them as one row, with the
other publishers on an "Also:" line.

Its last tab, Statistics, shows per-publisher totals from a daily log the
Worker keeps in KV (`src/stats.js`): stories loaded, headlines rewritten or
kept, and stories opened from the page. `GET /v1/stats` returns the totals
and `POST /v1/views` records an opened story; both need the password.

The page offers a "Give feedback" link, which opens an email, when the
`FEEDBACK_EMAIL` variable is set.

The page is behind a password: the browser asks for one, any user name is
accepted, and the password is the `WEB_PASSWORD` secret. Set it with
`npx wrangler secret put WEB_PASSWORD`; until then the page answers 503. The
data addresses stay open on the `workers.dev` address, which the app uses,
and need the password on any other address.

When what it gets is more than 30 minutes old, the app also sends
`POST /v1/sections/<ID>/refresh`. That runs the steps above for the one
section straight away and returns the result. The server ignores the request
if the section was checked in the last 30 minutes.

A publisher that declines automated readers is not worked around: its story
is served with `"result": null` and the app reads it on the phone.

## Run it locally

```bash
npm install
```

```bash
npm run dev
```

Then, in another terminal, trigger one timed run and look at the result:

```bash
curl "http://localhost:8787/__scheduled?cron=*/5+*+*+*+*"
```

```bash
curl http://localhost:8787/v1/sections/TOP
```

Without a Claude key the run still reads articles and flags paywalls, but
leaves headlines alone. To rewrite locally, create `.dev.vars` (gitignored)
containing `ANTHROPIC_API_KEY=...`.

## Tests

```bash
npm test
```

Runs the tests in `test/`: the feed parser (`feeds.js`) and the paywall rules
(`article.js`). They need no network and no Cloudflare account. The paywall
tests mirror the app's `PaywallDetectorTests.swift`; change the two together.

## Deploy

1. Sign in: `npx wrangler login`
2. Create the store: `npx wrangler kv namespace create NEWS`, and put the id it prints in `wrangler.toml`.
3. Add the Claude key as a secret: `npx wrangler secret put ANTHROPIC_API_KEY`
   Or use no key at all: Cloudflare's
   [federated credentials](https://developers.cloudflare.com/workers/configuration/federated-credentials/anthropic/)
   let the deployed Worker call Claude as itself. Add a
   `[[federated_credentials]]` block with `binding = "CLAUDE"` to the
   config; `deploy.sh` takes it from `federated-credentials.toml` in the
   notes repo. With both, the binding is used and the key is the fallback.
4. `npm run deploy`

The Worker logs one line per run with the number of articles read, refused
and rewritten, and the Claude tokens used: `npx wrangler tail`.

## Limits this is built around

- 50 outside requests per run on the free Workers plan: up to 11 feeds plus
  18 articles and 18 Claude calls. This is why each run handles one section.
- About 1,000 KV writes a day on the free plan: this schedule makes about 160: one for
  the section and one for the log on each run, plus one per opened story.
