// News Rewrite server: reads publisher feeds and articles on a timer,
// rewrites the headlines, and serves one small JSON file per section.
//
//   GET /v1/sections/<ID>   the section's stories, with results where ready
//
// A story's `result` is null when the publisher declined the server's
// request or the story is still waiting; the app then reads it itself.

import { SECTIONS, loadSection } from './feeds.js';
import { readArticle, canRewrite } from './article.js';
import { makeRewriter } from './rewrite.js';

/** Articles read per run. Keeps a run inside the Workers limit of 50 outside requests. */
const ARTICLES_PER_RUN = 14;
/** Articles read at the same time. */
const PARALLEL = 4;
/** A story that keeps failing is left to the app after this many tries. */
const MAX_TRIES = 3;
const OTHER_SECTIONS = Object.keys(SECTIONS).filter((id) => id !== 'TOP');

const key = (id) => `section:${id}`;

async function storyID(link) {
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(link));
  return [...new Uint8Array(bytes).slice(0, 8)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** The section's current stories, carrying over what earlier runs worked out. */
async function refresh(id, env) {
  const [fresh, saved] = await Promise.all([loadSection(id), env.NEWS.get(key(id), 'json')]);
  // A failed fetch of every feed must not wipe a good list.
  if (fresh.length === 0) return saved ? { doc: saved, before: JSON.stringify(saved.stories) } : null;
  const known = new Map((saved?.stories ?? []).map((story) => [story.link, story]));
  const stories = await Promise.all(
    fresh.map(async (item) => {
      const old = known.get(item.link);
      return old
        ? { ...old, title: item.title, date: item.date ?? old.date }
        : { id: await storyID(item.link), ...item, result: null, done: false, tries: 0 };
    }),
  );
  return { doc: { section: id, stories }, before: JSON.stringify(saved?.stories ?? null) };
}

async function process(story, rewrite, stats) {
  const page = await readArticle(story.link);
  stats.read++;
  if (page.refused) {
    stats.refused++;
    story.done = true;
    return;
  }
  if (page.failed) {
    story.tries++;
    story.done = story.tries >= MAX_TRIES;
    return;
  }
  const result = { headline: null, paywall: page.paywall, wasRead: true, imageURL: page.imageURL };
  story.result = result;
  if (!canRewrite(story.title, page.text, page.paywall)) {
    story.done = true;
    return;
  }
  // Without a key the story stays open, to be rewritten once there is one.
  if (!rewrite) return;
  try {
    const { headline, usage } = await rewrite(story.title, page.text);
    result.headline = headline;
    stats.rewritten++;
    stats.input += usage.input;
    stats.output += usage.output;
    story.done = true;
  } catch (error) {
    console.log(`rewrite failed: ${error?.status ?? ''} ${error?.message ?? error}`);
    story.tries++;
    story.done = story.tries >= MAX_TRIES;
  }
}

async function run(env, ids) {
  const rewrite = env.ANTHROPIC_API_KEY ? makeRewriter(env.ANTHROPIC_API_KEY) : null;
  const stats = { read: 0, refused: 0, rewritten: 0, input: 0, output: 0 };
  let budget = ARTICLES_PER_RUN;
  for (const id of ids) {
    const state = await refresh(id, env);
    if (!state) continue;
    const { doc, before } = state;
    const waiting = doc.stories.filter((story) => !story.done).slice(0, budget);
    budget -= waiting.length;
    for (let i = 0; i < waiting.length; i += PARALLEL) {
      await Promise.all(waiting.slice(i, i + PARALLEL).map((story) => process(story, rewrite, stats)));
    }
    // KV allows few writes a day, so only changed sections are written.
    if (JSON.stringify(doc.stories) !== before) {
      doc.updated = new Date().toISOString();
      await env.NEWS.put(key(id), JSON.stringify(doc));
    }
  }
  console.log(`${ids.join('+')}: ${JSON.stringify(stats)}`);
  return stats;
}

/** Top stories every run, plus one other section in turn. */
function sectionsFor(time) {
  const slot = Math.floor(time / (5 * 60 * 1000));
  return ['TOP', OTHER_SECTIONS[slot % OTHER_SECTIONS.length]];
}

export default {
  async scheduled(controller, env, ctx) {
    ctx.waitUntil(run(env, sectionsFor(controller.scheduledTime)));
  },

  async fetch(request, env) {
    const url = new URL(request.url);
    const match = url.pathname.match(/^\/v1\/sections\/([A-Z]+)$/);
    if (request.method !== 'GET' || !match || !SECTIONS[match[1]]) {
      return new Response('Not found', { status: 404 });
    }
    const doc = await env.NEWS.get(key(match[1]), 'json');
    if (!doc) return new Response('Not ready', { status: 503 });
    // The app only needs the stories and their results.
    const stories = doc.stories.map(({ id, title, publisher, host, link, date, result }) => ({
      id, title, publisher, host, link, date, result,
    }));
    return Response.json(
      { section: doc.section, updated: doc.updated, stories },
      { headers: { 'Cache-Control': 'public, max-age=120' } },
    );
  },
};
