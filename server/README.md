# News Rewrite server

A Cloudflare Worker that does the slow work ahead of time, so the app opens
with finished headlines.

Every 5 minutes it:

1. reads publisher RSS feeds for Top stories and one other section (`src/feeds.js`),
2. reads up to 14 articles it has not seen, and judges whether each is paywalled (`src/article.js`),
3. asks Claude Haiku to rewrite each headline so it states the main point (`src/rewrite.js`),
4. stores one JSON value per section in Workers KV.

The app fetches `GET /v1/sections/<ID>` (`TOP`, `WORLD`, `NATION`, `BUSINESS`,
`TECHNOLOGY`, `SCIENCE`, `HEALTH`, `SPORTS`, `ENTERTAINMENT`).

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

## Deploy

1. Sign in: `npx wrangler login`
2. Create the store: `npx wrangler kv namespace create NEWS`, and put the id it prints in `wrangler.toml`.
3. Add the Claude key as a secret: `npx wrangler secret put ANTHROPIC_API_KEY`
4. `npm run deploy`

The Worker logs one line per run with the number of articles read, refused
and rewritten, and the Claude tokens used: `npx wrangler tail`.

## Limits this is built around

- 50 outside requests per run on the free Workers plan: about 18 feeds plus
  14 articles and 14 Claude calls.
- About 1,000 KV writes a day on the free plan: a section is written only
  when it changed.
