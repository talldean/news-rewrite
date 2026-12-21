// Tests for the feed parser. Run with `npm test`.
import test from 'node:test';
import assert from 'node:assert/strict';
import { parseFeed, decode } from '../src/feeds.js';

const rss = (items) => `<?xml version="1.0"?><rss version="2.0"><channel><title>Feed</title>${items}</channel></rss>`;

test('reads an RSS item', () => {
  const items = parseFeed(rss(`
    <item>
      <title>Council approves new bridge</title>
      <link>https://example.com/news/bridge</link>
      <pubDate>Mon, 21 Dec 2026 10:30:00 GMT</pubDate>
    </item>`));
  assert.deepEqual(items, [
    { title: 'Council approves new bridge', link: 'https://example.com/news/bridge', date: '2026-12-21T10:30:00.000Z' },
  ]);
});

test('keeps items in feed order', () => {
  const items = parseFeed(rss(`
    <item><title>First</title><link>https://example.com/1</link></item>
    <item><title>Second</title><link>https://example.com/2</link></item>`));
  assert.deepEqual(items.map((item) => item.title), ['First', 'Second']);
});

test('reads an Atom entry, taking the link from its href', () => {
  const items = parseFeed(`<feed xmlns="http://www.w3.org/2005/Atom">
    <entry>
      <title>Rover finds ice</title>
      <link rel="alternate" href="https://example.com/science/ice"/>
      <published>2026-12-21T10:30:00Z</published>
      <updated>2026-12-21T12:00:00Z</updated>
    </entry></feed>`);
  assert.deepEqual(items, [
    { title: 'Rover finds ice', link: 'https://example.com/science/ice', date: '2026-12-21T10:30:00.000Z' },
  ]);
});

test('reads CDATA, entities and markup in a title', () => {
  const items = parseFeed(rss(`
    <item><title><![CDATA[Markets & money: <i>what</i> changed]]></title><link>https://example.com/a</link></item>
    <item><title>AT&amp;T and &#8220;the deal&#8221; &#x2014; live</title><link>https://example.com/b</link></item>
    <item><title>  Spread
       over   lines </title><link>https://example.com/c</link></item>`));
  assert.deepEqual(items.map((item) => item.title), [
    'Markets & money: what changed',
    'AT&T and “the deal” — live',
    'Spread over lines',
  ]);
});

test('decodes an escaped address', () => {
  const items = parseFeed(rss('<item><title>Story</title><link>https://example.com/s?a=1&amp;b=2</link></item>'));
  assert.equal(items[0].link, 'https://example.com/s?a=1&b=2');
});

test('drops an item with no title or no web address', () => {
  const items = parseFeed(rss(`
    <item><link>https://example.com/untitled</link></item>
    <item><title>No link</title></item>
    <item><title>Script</title><link>javascript:alert(1)</link></item>
    <item><title>Kept</title><link>https://example.com/kept</link></item>`));
  assert.deepEqual(items.map((item) => item.title), ['Kept']);
});

test('drops live streams and video pages', () => {
  const items = parseFeed(rss(`
    <item><title>Live: election results</title><link>https://example.com/a</link></item>
    <item><title>WATCH: the launch</title><link>https://example.com/b</link></item>
    <item><title>Rocket launch</title><link>https://example.com/video/launch</link></item>
    <item><title>Blog</title><link>https://example.com/live/blog</link></item>
    <item><title>Liverpool win the cup</title><link>https://example.com/sport/liverpool</link></item>
    <item><title>Watchdog fines bank</title><link>https://example.com/business/fine</link></item>`));
  assert.deepEqual(items.map((item) => item.title), ['Liverpool win the cup', 'Watchdog fines bank']);
});

test('leaves the date empty when it is missing or unreadable', () => {
  const items = parseFeed(rss(`
    <item><title>No date</title><link>https://example.com/a</link></item>
    <item><title>Bad date</title><link>https://example.com/b</link><pubDate>sometime last week</pubDate></item>`));
  assert.deepEqual(items.map((item) => item.date), [null, null]);
});

test('an empty or broken feed has no items', () => {
  assert.deepEqual(parseFeed(rss('')), []);
  assert.deepEqual(parseFeed(''), []);
  assert.deepEqual(parseFeed('<rss><channel><item><title>Cut off'), []);
});

test('decode handles named, decimal and hexadecimal entities', () => {
  assert.equal(decode('&lt;b&gt; &quot;x&quot; &apos;y&apos; &amp; &#65;&#x42;'), '<b> "x" \'y\' & AB');
  // An unknown name is left as it was.
  assert.equal(decode('&unknown; &amp;'), '&unknown; &');
});
