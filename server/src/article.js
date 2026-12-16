// Reads one article page and judges whether it is behind a paywall.
// The rules mirror the app's PaywallDetector.swift and ArticleMatch; keep
// the two in step.

import { USER_AGENT, decode } from './feeds.js';

const WALL_WORDING =
  /subscribe to (continue|keep) reading|subscribe to read|to continue reading|already a subscriber|this (article|story|content) is (for|exclusive to) subscribers|subscribers only|subscriber-only|unlock this (article|story)|reached your (free )?(article )?limit|create (a |your )?free account to (continue|read|keep)/i;
const WALL_ELEMENT =
  '[class*="paywall" i], [id*="paywall" i], [data-testid*="paywall" i], [class*="regwall" i], [id*="regwall" i]';

/** Below this many characters, a news article was probably cut off. */
const SHORT_ARTICLE = 1200;
/** Pages larger than this are not read. */
const MAX_PAGE_BYTES = 3_000_000;

/**
 * Fetches `url` as an ordinary reader with no cookies.
 * Returns `{ refused: true }` when the publisher declines automated readers
 * (the app then reads the story on the phone), `{ failed: true }` on other
 * errors, or `{ text, paywall, imageURL }`.
 */
export async function readArticle(url) {
  let response;
  try {
    response = await fetch(url, {
      headers: { 'User-Agent': USER_AGENT, Accept: 'text/html' },
      redirect: 'follow',
      signal: AbortSignal.timeout(12000),
    });
  } catch {
    return { failed: true };
  }
  if ([401, 403, 429, 451].includes(response.status)) return { refused: true };
  if (!response.ok) return { failed: true };
  const type = response.headers.get('content-type') ?? '';
  const length = Number(response.headers.get('content-length') ?? 0);
  if (!type.includes('html') || length > MAX_PAGE_BYTES) return { failed: true };

  const page = { paragraphs: [], current: null, data: '', image: null, hasWallElement: false };
  const flush = () => {
    if (page.current !== null) {
      const text = decode(page.current).replace(/\s+/g, ' ').trim();
      // Short paragraphs are mostly captions, bylines and menus.
      if (text.length > 40) page.paragraphs.push(text);
    }
    page.current = null;
  };
  const rewriter = new HTMLRewriter()
    .on('p', {
      element() {
        flush();
        page.current = '';
      },
      text(chunk) {
        if (page.current !== null) page.current += chunk.text;
      },
    })
    .on('script[type="application/ld+json"]', {
      text(chunk) {
        if (page.data.length < 200_000) page.data += chunk.text;
      },
    })
    .on('meta[property="og:image"], meta[name="twitter:image"]', {
      element(element) {
        page.image ??= element.getAttribute('content');
      },
    })
    .on(WALL_ELEMENT, {
      element() {
        page.hasWallElement = true;
      },
    });
  try {
    await rewriter.transform(response).arrayBuffer();
  } catch {
    return { failed: true };
  }
  flush();

  const text = page.paragraphs.join('\n');
  const declared = (page.data.match(/"isAccessibleForFree"\s*:\s*"?(true|false)/i) || [])[1];
  const reading = {
    text,
    declaredFree: declared ? declared.toLowerCase() === 'true' : null,
    hasWallWording: WALL_WORDING.test(text),
    hasWallElement: page.hasWallElement,
  };
  let imageURL = null;
  try {
    if (page.image) imageURL = new URL(decode(page.image), response.url || url).href;
  } catch {}
  return { text, paywall: classify(reading), imageURL };
}

export function classify(page) {
  const isShort = page.text.length < SHORT_ARTICLE;
  if (page.declaredFree === false) return 'paywalled';
  if (page.hasWallWording) return isShort ? 'paywalled' : 'unsure';
  if (page.hasWallElement && isShort) return 'paywalled';
  if (page.declaredFree === true) return 'free';
  return isShort ? 'unsure' : 'free';
}

/** True when a paywall cut the article off, leaving too little for a headline. */
export function isCutOff(text, paywall) {
  return paywall === 'paywalled' && text.length < 2 * SHORT_ARTICLE;
}

const COMMON_WORDS = new Set([
  'that', 'this', 'with', 'from', 'after', 'over', 'into', 'says', 'said', 'have', 'will',
  'their', 'what', 'here', 'about', 'more', 'than', 'when', 'were', 'been', 'they', 'your',
]);

/** Checks that the text is the article the headline belongs to. */
export function isAbout(title, text) {
  const words = new Set(
    title.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter((w) => w.length >= 4 && !COMMON_WORDS.has(w)),
  );
  if (words.size === 0) return true;
  const body = text.toLowerCase();
  const found = [...words].filter((w) => body.includes(w)).length;
  return found >= Math.min(2, words.size) && found / words.size >= 0.5;
}

/** Whether there is enough of the right article to base a headline on. */
export function canRewrite(title, text, paywall) {
  return text.length >= 400 && !isCutOff(text, paywall) && isAbout(title, text);
}
