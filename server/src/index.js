// News Rewrite server: reads publisher feeds and articles on a timer,
// rewrites the headlines, and serves one small JSON file per section.
//
//   GET  /v1/sections/<ID>           the section's stories, with results where ready;
//                                    stories reporting one event share a `group`
//   GET  /                           the web version of the app (page.html),
//                                    behind the WEB_PASSWORD secret; offers a
//                                    feedback link when FEEDBACK_EMAIL is set
//   GET  /v1/stats?days=7|30         per-publisher totals from the daily log
//   POST /v1/views                   records that a story was opened
//   POST /v1/seen                    records headlines that came on screen
//   GET  /icon.png                   the app icon, for that page
//   POST /v1/sections/<ID>/refresh   the same, after refreshing the section
//                                    now if it has not been checked lately
//
// A story's `result` is null when the publisher declined the server's
// request or the story is still waiting; the app then reads it itself.

import { SECTIONS, loadSection } from './feeds.js';
import { readArticle, canRewrite } from './article.js';
import { makeRewriter } from './rewrite.js';
import { makeTally, saveTally, summarize } from './stats.js';
import page from './page.html';
import icon from './icon.png';

/**
 * Articles read per run. A run handles one section: up to 11 feeds, then an
 * article fetch and a Claude call for each of these, and one more Claude
 * call to group the stories, inside the Workers limit of 50 outside requests.
 */
const ARTICLES_PER_RUN = 18;
/** Articles read at the same time. */
const PARALLEL = 4;
/** A story that keeps failing is left to the app after this many tries. */
const MAX_TRIES = 3;
/** A section checked more recently than this is not refreshed on request. */
const REFRESH_AFTER_MS = 30 * 60 * 1000;
/** The order of a two-hourly burst of runs. Top stories gets two turns. */
const RUN_ORDER = ['TOP', ...Object.keys(SECTIONS).filter((id) => id !== 'TOP'), 'TOP'];
/** Minutes between the runs of a burst; matches the cron line in wrangler.toml. */
const RUN_SPACING_MINUTES = 2;

/** The longest report of opened or seen stories the server reads, in characters. */
const MAX_REPORT_LENGTH = 4000;

const key = (id) => `section:${id}`;

/** The version (for example 0.1.25) deploy.sh gave this deployment; empty when it gave none. */
const version = (env) => (/^\d+(\.\d+){0,3}$/.test(env.VERSION ?? '') ? env.VERSION : '');

async function storyID(link) {
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(link));
  return [...new Uint8Array(bytes).slice(0, 8)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** The section's current stories, carrying over what earlier runs worked out. */
/**
 * Finished stories in the other sections, by link. A story listed in two
 * sections is read and rewritten once, and reads the same in both.
 */
async function finishedElsewhere(id, env) {
  const others = Object.keys(SECTIONS).filter((other) => other !== id);
  const docs = await Promise.all(others.map((other) => env.NEWS.get(key(other), 'json')));
  const finished = new Map();
  for (const doc of docs) {
    for (const story of doc?.stories ?? []) {
      if (story.done && story.result && !finished.has(story.link)) finished.set(story.link, story);
    }
  }
  return finished;
}

async function refresh(id, env, tally) {
  const [fresh, saved, elsewhere] = await Promise.all([
    loadSection(id),
    env.NEWS.get(key(id), 'json'),
    finishedElsewhere(id, env),
  ]);
  // A failed fetch of every feed must not wipe a good list.
  if (fresh.length === 0) return saved ? { doc: saved, before: JSON.stringify(saved.stories) } : null;
  const known = new Map((saved?.stories ?? []).map((story) => [story.link, story]));
  const stories = await Promise.all(
    fresh.map(async (item) => {
      const old = known.get(item.link);
      if (old) return { ...old, title: item.title, date: item.date ?? old.date };
      tally.add(item.publisher, 'loaded');
      const twin = elsewhere.get(item.link);
      if (twin) return { id: twin.id, ...item, result: twin.result, done: true, tries: 0 };
      return { id: await storyID(item.link), ...item, result: null, done: false, tries: 0 };
    }),
  );
  return { doc: { section: id, stories, grouped: saved?.grouped }, before: JSON.stringify(saved?.stories ?? null) };
}

async function process(story, rewrite, stats, tally) {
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
    if (headline) tally.add(story.publisher, headline === story.title ? 'kept' : 'rewritten');
    stats.rewritten++;
    stats.input += usage.input;
    stats.via[usage.via] = (stats.via[usage.via] ?? 0) + 1;
    stats.output += usage.output;
    story.done = true;
  } catch (error) {
    console.log(`rewrite failed: ${error?.status ?? ''} ${error?.message ?? error}`);
    story.tries++;
    story.done = story.tries >= MAX_TRIES;
  }
}

async function run(env, ids) {
  const rewrite = makeRewriter({ binding: env.CLAUDE, apiKey: env.ANTHROPIC_API_KEY });
  // `via` counts rewrites by the credential that made them.
  const stats = { read: 0, refused: 0, rewritten: 0, input: 0, output: 0, via: {} };
  const tally = makeTally();
  let budget = ARTICLES_PER_RUN;
  for (const id of ids) {
    const state = await refresh(id, env, tally);
    if (!state) continue;
    const { doc, before } = state;
    const waiting = doc.stories.filter((story) => !story.done).slice(0, budget);
    budget -= waiting.length;
    for (let i = 0; i < waiting.length; i += PARALLEL) {
      await Promise.all(waiting.slice(i, i + PARALLEL).map((story) => process(story, rewrite, stats, tally)));
    }
    // After the rewrites, so that the grouping can use the new headlines.
    if (rewrite) await group(doc, rewrite, stats);
    // `checked` is the server's heartbeat: the app warns when it is old.
    const now = new Date().toISOString();
    if (JSON.stringify(doc.stories) !== before) doc.updated = now;
    doc.checked = now;
    await env.NEWS.put(key(id), JSON.stringify(doc));
  }
  await saveTally(env, tally, { run: true });
  console.log(`${ids.join('+')}: ${JSON.stringify(stats)}`);
  return stats;
}

/**
 * Marks the stories that report the same event, so the app can show one row
 * for them. Each such story gets `group`, the ID of the first story in its
 * set. One Claude call for the whole section, made only when the list of
 * stories has changed since the last one. A failed call leaves the marks as
 * they were, to be tried again on the next run.
 */
async function group(doc, rewrite, stats) {
  // The leading number changes when the grouping method does, so every section is done again.
  const links = ['2', ...doc.stories.map((story) => story.link).sort()].join('\n');
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(links));
  const mark = [...new Uint8Array(bytes).slice(0, 8)].map((b) => b.toString(16).padStart(2, '0')).join('');
  if (doc.grouped === mark || doc.stories.length < 2) return;
  try {
    const { groups, usage } = await rewrite.group(
      // The rewritten headline, where there is one, says more about the story.
      doc.stories.map((story) => ({ headline: story.result?.headline || story.title, publisher: story.publisher })),
    );
    for (const story of doc.stories) delete story.group;
    for (const members of groups) {
      for (const index of members) doc.stories[index].group = doc.stories[members[0]].id;
    }
    doc.grouped = mark;
    stats.groups = (stats.groups ?? 0) + groups.length;
    stats.input += usage.input;
    stats.output += usage.output;
  } catch (error) {
    console.log(`grouping failed: ${error?.status ?? ''} ${error?.message ?? error}`);
  }
}

/** The one section this run handles, from its place in the burst. */
function sectionsFor(time) {
  const slot = Math.floor(new Date(time).getUTCMinutes() / RUN_SPACING_MINUTES);
  return [RUN_ORDER[slot % RUN_ORDER.length]];
}

/**
 * Refreshes a section because an app asked, unless it was checked lately
 * or another request is already doing so. Anyone can call this, so the
 * interval is what bounds the work: each article is still read only once.
 */
async function refreshOnRequest(env, id) {
  const doc = await env.NEWS.get(key(id), 'json');
  const age = doc?.checked ? Date.now() - Date.parse(doc.checked) : Infinity;
  if (age < REFRESH_AFTER_MS) return;
  const lock = `lock:${id}`;
  if (await env.NEWS.get(lock)) return;
  await env.NEWS.put(lock, '1', { expirationTtl: 120 });
  await run(env, [id]);
}

/**
 * Light protection for the web page: the browser's own password box (HTTP
 * Basic). Any user name is accepted; the password is the WEB_PASSWORD
 * secret. Returns a response to send instead, or null to carry on. With no
 * password set the page stays closed.
 */
async function refuse(request, env) {
  if (!env.WEB_PASSWORD) return new Response('The web page is not set up.', { status: 503 });
  let given = '';
  const [scheme, encoded] = (request.headers.get('Authorization') ?? '').split(' ');
  if (scheme === 'Basic' && encoded) {
    try {
      const decoded = new TextDecoder().decode(Uint8Array.from(atob(encoded), (c) => c.charCodeAt(0)));
      given = decoded.slice(decoded.indexOf(':') + 1);
    } catch {
      // Not valid Base64: treated as no password.
    }
  }
  // Compare digests, so the time taken says nothing about the password.
  const digest = (text) => crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  const [a, b] = (await Promise.all([digest(given), digest(env.WEB_PASSWORD)])).map((d) => new Uint8Array(d));
  let difference = 0;
  for (let i = 0; i < a.length; i++) difference |= a[i] ^ b[i];
  if (difference === 0) return null;
  return new Response('Password needed.', {
    status: 401,
    headers: { 'WWW-Authenticate': 'Basic realm="News Rewrite", charset="UTF-8"', 'Cache-Control': 'no-store' },
  });
}

export default {
  async scheduled(controller, env, ctx) {
    ctx.waitUntil(run(env, sectionsFor(controller.scheduledTime)));
  },

  async fetch(request, env) {
    const url = new URL(request.url);
    // The app's icon, for the page's title and browser tab. Not secret, and
    // browsers do not always send the password when fetching a tab icon.
    if (url.pathname === '/icon.png' && request.method === 'GET') {
      return new Response(icon, {
        headers: { 'Content-Type': 'image/png', 'Cache-Control': 'public, max-age=86400' },
      });
    }
    // The app fetches its data from the workers.dev address. The web page,
    // and any other address the Worker is given, asks for the password.
    // The app has no password: on workers.dev it may read sections and
    // statistics, and report an opened story.
    const forApp = url.hostname.endsWith('.workers.dev')
      && (url.pathname.startsWith('/v1/sections/')
        || (url.pathname === '/v1/stats' && request.method === 'GET')
        || (['/v1/views', '/v1/seen'].includes(url.pathname) && request.method === 'POST'));
    if (!forApp) {
      const refusal = await refuse(request, env);
      if (refusal) return refusal;
    }
    if (url.pathname === '/' && request.method === 'GET') {
      // Only a plain address is put into the page; anything else leaves it out.
      const feedback = /^[\w.+-]+@[\w.-]+$/.test(env.FEEDBACK_EMAIL ?? '') ? env.FEEDBACK_EMAIL : '';
      return new Response(page.replace('%FEEDBACK_EMAIL%', feedback).replace('%VERSION%', version(env)), {
        headers: {
          'Content-Type': 'text/html; charset=utf-8',
          'Cache-Control': 'no-store',
          // A personal page: keep it out of search engines.
          'X-Robots-Tag': 'noindex, nofollow',
          'Content-Security-Policy':
            "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src https: http:; connect-src 'self'; base-uri 'none'; form-action 'none'",
        },
      });
    }
    if (url.pathname === '/v1/stats' && request.method === 'GET') {
      const days = { 7: 7, 30: 30 }[url.searchParams.get('days')] ?? null;
      return Response.json({ ...(await summarize(env, days)), version: version(env) }, {
        headers: { 'Cache-Control': 'no-store' },
      });
    }
    if (['/v1/views', '/v1/seen'].includes(url.pathname) && request.method === 'POST') {
      // `views` takes { section, id } for an opened story; `seen` takes
      // { section, ids } for headlines that came on screen, sent in batches.
      // The publisher comes from the server's own list, not from the request.
      // Open to the app without a password, so the body is kept small and
      // only stories the server lists are counted.
      const field = url.pathname === '/v1/seen' ? 'seen' : 'viewed';
      const text = await request.text();
      let sent = null;
      try {
        if (text.length <= MAX_REPORT_LENGTH) sent = JSON.parse(text);
      } catch {}
      const wanted = new Set(field === 'seen' ? [sent?.ids].flat() : [sent?.id]);
      const doc = SECTIONS[sent?.section] ? await env.NEWS.get(key(sent.section), 'json') : null;
      const stories = (doc?.stories ?? []).filter((item) => wanted.has(item.id));
      if (stories.length === 0) return new Response('Unknown story', { status: 404 });
      const tally = makeTally();
      for (const story of stories) tally.add(story.publisher, field);
      await saveTally(env, tally);
      return new Response(null, { status: 204 });
    }
    const match = url.pathname.match(/^\/v1\/sections\/([A-Z]+)(\/refresh)?$/);
    if (!match || !SECTIONS[match[1]]) return new Response('Not found', { status: 404 });
    const refreshing = Boolean(match[2]);
    if (request.method !== (refreshing ? 'POST' : 'GET')) {
      return new Response('Method not allowed', { status: 405 });
    }
    if (refreshing) await refreshOnRequest(env, match[1]);
    const doc = await env.NEWS.get(key(match[1]), 'json');
    if (!doc) return new Response('Not ready', { status: 503 });
    // The app only needs the stories and their results.
    // `group` is the same on stories that report one event, and absent on the rest.
    const stories = doc.stories.map(({ id, title, publisher, host, link, date, result, group }) => ({
      id, title, publisher, host, link, date, result, group,
    }));
    return Response.json(
      { section: doc.section, updated: doc.updated, checked: doc.checked ?? doc.updated, stories },
      { headers: { 'Cache-Control': refreshing ? 'no-store' : 'public, max-age=120' } },
    );
  },
};
