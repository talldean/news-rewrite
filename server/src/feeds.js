// Publisher feeds for each section. Sections use the same IDs as the app.
// Every feed here answered a plain request with current items when added
// (Dec 2026). Each publisher appears at most once per section.

const f = (publisher, url) => ({ publisher, url });

export const SECTIONS = {
  TOP: [
    f('BBC', 'https://feeds.bbci.co.uk/news/rss.xml'),
    f('NPR', 'https://feeds.npr.org/1001/rss.xml'),
    f('CBS News', 'https://www.cbsnews.com/latest/rss/main'),
    f('ABC News', 'https://abcnews.go.com/abcnews/topstories'),
    f('NBC News', 'https://feeds.nbcnews.com/nbcnews/public/news'),
    f('PBS News', 'https://www.pbs.org/newshour/feeds/rss/headlines'),
    f('Al Jazeera', 'https://www.aljazeera.com/xml/rss/all.xml'),
    f('CNBC', 'https://www.cnbc.com/id/100003114/device/rss/rss.html'),
    f('The New York Times', 'https://rss.nytimes.com/services/xml/rss/nyt/HomePage.xml'),
    f('The Washington Post', 'https://feeds.washingtonpost.com/rss/national'),
    f('Los Angeles Times', 'https://www.latimes.com/world-nation/rss2.0.xml'),
  ],
  WORLD: [
    f('BBC', 'https://feeds.bbci.co.uk/news/world/rss.xml'),
    f('NPR', 'https://feeds.npr.org/1004/rss.xml'),
    f('CBS News', 'https://www.cbsnews.com/latest/rss/world'),
    f('ABC News', 'https://abcnews.go.com/abcnews/internationalheadlines'),
    f('NBC News', 'https://feeds.nbcnews.com/nbcnews/public/world'),
    f('PBS News', 'https://www.pbs.org/newshour/feeds/rss/world'),
  ],
  NATION: [
    f('NPR', 'https://feeds.npr.org/1003/rss.xml'),
    f('CBS News', 'https://www.cbsnews.com/latest/rss/us'),
    f('ABC News', 'https://abcnews.go.com/abcnews/usheadlines'),
    f('PBS News', 'https://www.pbs.org/newshour/feeds/rss/nation'),
    f('BBC', 'https://feeds.bbci.co.uk/news/world/us_and_canada/rss.xml'),
  ],
  BUSINESS: [
    f('BBC', 'https://feeds.bbci.co.uk/news/business/rss.xml'),
    f('NPR', 'https://feeds.npr.org/1006/rss.xml'),
    f('CBS News', 'https://www.cbsnews.com/latest/rss/moneywatch'),
    f('ABC News', 'https://abcnews.go.com/abcnews/moneyheadlines'),
    f('CNBC', 'https://www.cnbc.com/id/10001147/device/rss/rss.html'),
    f('PBS News', 'https://www.pbs.org/newshour/feeds/rss/economy'),
  ],
  TECHNOLOGY: [
    f('BBC', 'https://feeds.bbci.co.uk/news/technology/rss.xml'),
    f('NPR', 'https://feeds.npr.org/1019/rss.xml'),
    f('CBS News', 'https://www.cbsnews.com/latest/rss/technology'),
    f('ABC News', 'https://abcnews.go.com/abcnews/technologyheadlines'),
    f('CNBC', 'https://www.cnbc.com/id/19854910/device/rss/rss.html'),
    f('Ars Technica', 'https://feeds.arstechnica.com/arstechnica/index'),
    f('The Verge', 'https://www.theverge.com/rss/index.xml'),
  ],
  SCIENCE: [
    f('BBC', 'https://feeds.bbci.co.uk/news/science_and_environment/rss.xml'),
    f('NPR', 'https://feeds.npr.org/1007/rss.xml'),
    f('CBS News', 'https://www.cbsnews.com/latest/rss/science'),
    f('PBS News', 'https://www.pbs.org/newshour/feeds/rss/science'),
    f('Ars Technica', 'https://feeds.arstechnica.com/arstechnica/science'),
  ],
  HEALTH: [
    f('BBC', 'https://feeds.bbci.co.uk/news/health/rss.xml'),
    f('NPR', 'https://feeds.npr.org/1128/rss.xml'),
    f('CBS News', 'https://www.cbsnews.com/latest/rss/health'),
    f('ABC News', 'https://abcnews.go.com/abcnews/healthheadlines'),
    f('PBS News', 'https://www.pbs.org/newshour/feeds/rss/health'),
    f('NBC News', 'https://feeds.nbcnews.com/nbcnews/public/health'),
  ],
  SPORTS: [
    f('BBC', 'https://feeds.bbci.co.uk/sport/rss.xml'),
    f('NPR', 'https://feeds.npr.org/1055/rss.xml'),
    f('ABC News', 'https://abcnews.go.com/abcnews/sportsheadlines'),
    f('CBS Sports', 'https://www.cbssports.com/rss/headlines/'),
    f('ESPN', 'https://www.espn.com/espn/rss/news'),
  ],
  ENTERTAINMENT: [
    f('BBC', 'https://feeds.bbci.co.uk/news/entertainment_and_arts/rss.xml'),
    f('NPR', 'https://feeds.npr.org/1008/rss.xml'),
    f('CBS News', 'https://www.cbsnews.com/latest/rss/entertainment'),
    f('ABC News', 'https://abcnews.go.com/abcnews/entertainmentheadlines'),
  ],
};

export const USER_AGENT = 'Mozilla/5.0 (compatible; NewsRewrite/1.0)';

/** Stories older than this are left out. */
const MAX_AGE_MS = 48 * 3600 * 1000;
/** Stories kept per section. */
export const SECTION_SIZE = 40;

const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ' };

export function decode(text) {
  return text
    .replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1')
    .replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16)))
    .replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(Number(d)))
    .replace(/&(\w+);/g, (m, name) => ENTITIES[name] ?? m);
}

const tag = (block, name) =>
  (block.match(new RegExp(`<${name}(?:\\s[^>]*)?>([\\s\\S]*?)</${name}>`)) || [])[1];

/** The items of an RSS or Atom feed: `{ title, link, date }`, in feed order. */
export function parseFeed(xml) {
  const items = [];
  for (const match of xml.matchAll(/<(item|entry)[\s>][\s\S]*?<\/\1>/g)) {
    const block = match[0];
    const title = decode(tag(block, 'title') ?? '').replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim();
    const link = decode(
      tag(block, 'link')?.trim() || (block.match(/<link[^>]*href="([^"]+)"/) || [])[1] || '',
    ).trim();
    const stamp = tag(block, 'pubDate') ?? tag(block, 'published') ?? tag(block, 'updated') ?? tag(block, 'dc:date');
    const time = stamp ? Date.parse(decode(stamp).trim()) : NaN;
    if (!title || !/^https?:\/\//.test(link)) continue;
    // Live streams and video pages have no article to read.
    if (/^(live|watch)\b[:\s]/i.test(title) || /\/(live|video|videos)\//.test(link)) continue;
    items.push({ title, link, date: Number.isNaN(time) ? null : new Date(time).toISOString() });
  }
  return items;
}

/**
 * One list from several publishers' feeds. Each feed is already in its
 * publisher's own order, so the lists are interleaved: every publisher's
 * first story, then every second story, and so on.
 */
export function merge(feeds, now = Date.now()) {
  const seen = new Set();
  const out = [];
  const longest = Math.max(0, ...feeds.map((feed) => feed.items.length));
  for (let rank = 0; rank < longest && out.length < SECTION_SIZE; rank++) {
    for (const feed of feeds) {
      const item = feed.items[rank];
      if (!item || seen.has(item.link)) continue;
      if (item.date && now - Date.parse(item.date) > MAX_AGE_MS) continue;
      seen.add(item.link);
      out.push({ ...item, publisher: feed.publisher, host: new URL(item.link).hostname.replace(/^www\./, '') });
      if (out.length === SECTION_SIZE) break;
    }
  }
  return out;
}

export async function loadSection(id) {
  const feeds = await Promise.all(
    SECTIONS[id].map(async ({ publisher, url }) => {
      try {
        const response = await fetch(url, {
          headers: { 'User-Agent': USER_AGENT },
          signal: AbortSignal.timeout(10000),
        });
        if (!response.ok) return { publisher, items: [] };
        return { publisher, items: parseFeed(await response.text()) };
      } catch {
        return { publisher, items: [] };
      }
    }),
  );
  return merge(feeds);
}
