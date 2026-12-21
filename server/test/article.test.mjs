// Tests for the paywall rules. They mirror the app's PaywallDetectorTests.swift;
// keep the two in step. Run with `npm test`.
import test from 'node:test';
import assert from 'node:assert/strict';
import { classify, isCutOff, isAbout, canRewrite } from '../src/article.js';

const short = 'a'.repeat(1199);
const full = 'a'.repeat(1200);
const page = (text, { declaredFree = null, wording = false, element = false } = {}) => ({
  text,
  declaredFree,
  hasWallWording: wording,
  hasWallElement: element,
});

test('a full article with no signals is free', () => {
  assert.equal(classify(page(full)), 'free');
});

test('a short article with no signals is unsure', () => {
  assert.equal(classify(page(short)), 'unsure');
  assert.equal(classify(page('')), 'unsure');
});

test("the publisher's own declaration of a paywall wins", () => {
  assert.equal(classify(page(full, { declaredFree: false })), 'paywalled');
  assert.equal(classify(page(short, { declaredFree: false })), 'paywalled');
});

test('declared free is free even when short', () => {
  assert.equal(classify(page(short, { declaredFree: true })), 'free');
});

test('subscribe wording: a paywall when short, unsure when full', () => {
  assert.equal(classify(page(short, { wording: true })), 'paywalled');
  assert.equal(classify(page(full, { wording: true })), 'unsure');
  // Wording outranks the publisher saying the article is free.
  assert.equal(classify(page(full, { declaredFree: true, wording: true })), 'unsure');
});

test('a paywall element counts only on a short article', () => {
  assert.equal(classify(page(short, { element: true })), 'paywalled');
  assert.equal(classify(page(full, { element: true })), 'free');
  assert.equal(classify(page(short, { declaredFree: true, element: true })), 'paywalled');
});

test('cut off needs a paywall and little text', () => {
  assert.equal(isCutOff('a'.repeat(2399), 'paywalled'), true);
  assert.equal(isCutOff('a'.repeat(2400), 'paywalled'), false);
  assert.equal(isCutOff('a'.repeat(2399), 'unsure'), false);
  assert.equal(isCutOff('a'.repeat(2399), 'free'), false);
});

test("isAbout: the article must use the headline's words", () => {
  const text = 'The city council voted on Tuesday to approve a new bridge across the river.';
  assert.equal(isAbout('Council approves new bridge', text), true);
  assert.equal(isAbout("BRIDGE: Council's plan", 'the council has a bridge plan'), true);
  assert.equal(
    isAbout('Council approves new bridge', 'Subscribe today. Other stories: markets fall, storm warning issued.'),
    false,
  );
});

test('isAbout: a headline with no distinctive words always matches', () => {
  assert.equal(isAbout('What they said', 'unrelated'), true);
  assert.equal(isAbout('', ''), true);
});

test('isAbout: one word must appear, and at least half of several', () => {
  assert.equal(isAbout('Earthquake', 'An earthquake struck at dawn.'), true);
  assert.equal(isAbout('Earthquake', 'A storm struck at dawn.'), false);
  assert.equal(isAbout('Council approves bridge river', 'council bridge'), true);
  assert.equal(isAbout('Council approves bridge river', 'council only'), false);
});

test('canRewrite needs enough of the right article', () => {
  const about = 'The council approved the bridge. ';
  const long = about.repeat(100);
  assert.equal(canRewrite('Council approves bridge', long, 'free'), true);
  // Under 400 characters is too little to go on.
  assert.equal(canRewrite('Council approves bridge', about.repeat(5), 'free'), false);
  // A paywall cut it off.
  assert.equal(canRewrite('Council approves bridge', about.repeat(40), 'paywalled'), false);
  // A paywalled page that still shows the whole article can be used.
  assert.equal(canRewrite('Council approves bridge', long, 'paywalled'), true);
  // The page is about something else.
  assert.equal(canRewrite('Senate passes budget', long, 'free'), false);
});
