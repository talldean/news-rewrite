// A daily log of what the server did, per publisher, and the totals the
// web page's Statistics tab shows.
//
// Each UTC day has one KV value, `stats:YYYY-MM-DD`:
//   { "BBC": { loaded: 12, rewritten: 9, kept: 2, seen: 8, viewed: 3 }, ... }
//
//   loaded     a story from the publisher first appeared in a section
//   rewritten  the model replaced its headline
//   kept       the model judged its headline already clear
//   seen       its headline came on screen, on the web page or in the app
//   viewed     a reader opened it, from the web page or the app
//
// Beside the publishers, `@run` holds the time of the day's latest server run.
//
// A story listed in two sections counts in each. Two writers updating the
// same day at the same moment can lose a count; for a rough picture of one
// reader's news that is acceptable, and it keeps this to one write per run.

/** Days of log kept. */
const KEEP_DAYS = 400;
/** The log's key for the time of the latest run; no publisher is named this. */
const RUN = '@run';
const FIELDS = ['loaded', 'rewritten', 'kept', 'seen', 'viewed'];

const dayKey = (date) => `stats:${date.toISOString().slice(0, 10)}`;

/** Collects counts during a run, to be saved once at the end. */
export function makeTally() {
  const counts = {};
  return {
    counts,
    add(publisher, field) {
      if (!publisher || !FIELDS.includes(field)) return;
      const row = (counts[publisher] ??= {});
      row[field] = (row[field] ?? 0) + 1;
    },
  };
}

/**
 * Adds a tally to today's log. A server run passes `run`, which stamps the
 * log with the time even when the run found nothing new.
 */
export async function saveTally(env, tally, { run = false, now = new Date() } = {}) {
  if (!run && Object.keys(tally.counts).length === 0) return;
  const key = dayKey(now);
  const day = (await env.NEWS.get(key, 'json')) ?? {};
  for (const [publisher, row] of Object.entries(tally.counts)) {
    const total = (day[publisher] ??= {});
    for (const [field, count] of Object.entries(row)) total[field] = (total[field] ?? 0) + count;
  }
  if (run) day[RUN] = now.toISOString();
  await env.NEWS.put(key, JSON.stringify(day), { expirationTtl: KEEP_DAYS * 86400 });
}

/**
 * Totals per publisher over the last `days` days, or the whole log when
 * `days` is null. `since` is the first day that has any log at all, and
 * `lastRun` the time of the latest server run in the days covered.
 */
export async function summarize(env, days, now = new Date()) {
  const names = [];
  let cursor;
  do {
    const page = await env.NEWS.list({ prefix: 'stats:', cursor });
    names.push(...page.keys.map((key) => key.name));
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor);
  names.sort();
  const first = days ? dayKey(new Date(now.getTime() - (days - 1) * 86400000)) : '';
  const wanted = names.filter((name) => name >= first);
  const logs = await Promise.all(wanted.map((name) => env.NEWS.get(name, 'json')));
  const totals = {};
  let lastRun = null;
  for (const day of logs) {
    if (day?.[RUN] > (lastRun ?? '')) lastRun = day[RUN];
    for (const [publisher, row] of Object.entries(day ?? {})) {
      if (publisher === RUN) continue;
      const total = (totals[publisher] ??= { publisher, loaded: 0, rewritten: 0, kept: 0, seen: 0, viewed: 0 });
      for (const field of FIELDS) total[field] += row[field] ?? 0;
    }
  }
  return {
    since: names.length ? names[0].slice('stats:'.length) : null,
    days: wanted.length,
    lastRun,
    publishers: Object.values(totals),
  };
}
