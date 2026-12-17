// node functions/scorecard_sales_test.mjs
import { createRequire } from 'module';
const require = createRequire(import.meta.url);
const assert = require('assert');
const { _test } = require('./scorecard_sales.js');
const { records, monthFields, dayFields, touched, localParts } = _test;

const conv = (at) => [{ at: '2026-12-01T09:00:00.000', text: 'Lead added' }, { at, text: 'Converted to order' }];
const leads = [
  { id: 'L1', ownerId: '6', ownerName: 'Gokul', value: 50000, history: conv('2026-12-09T10:00:00.000') },
  { id: 'L2', ownerId: 'MN-TL1002', ownerName: 'Praveen', value: 30000, history: conv('2026-12-08T10:00:00.000') },
  { id: 'L3', ownerId: '65', value: 999, history: [...conv('2026-12-08T11:00:00.000'), { at: 'x', text: 'Order #7 deleted' }] },
  { id: 'L4', ownerId: '65', value: 5, history: conv('2026-11-30T23:00:00.000') },
];
const sales = [
  { handledById: '6', handledByName: 'Gokul', saleValue: 52000, billDate: '2026-12-09T00:00:00.000', leadId: 'L1' },
  { handledById: '65', handledByName: 'Kaaviya', saleValue: 8000.5, billDate: '2026-12-09T00:00:00.000' },
];
const schemes = [
  { handledById: '6', scheme: 'One Time Deposit', grams: 80.23, date: '2026-12-09T00:00:00.000' },
  { handledById: '67', scheme: 'Monthly Scheme (New)', amount: 10000, date: '2026-12-07T00:00:00.000' },
];
const recs = records(sales, schemes, leads);
const slotOf = { 6: 'gokul', 65: 'kaaviya', 67: 'nisha', 73: 'asha' };
const m = monthFields(recs, 2026, 12, slotOf);
assert.strictEqual(m.totalSalesActual, 52000 + 8000.5 + 30000, 'L1 counted once (its sale), L3 deleted, L4 is November');
assert.strictEqual(m.salesOrdersActual, 3);
assert.strictEqual(m.gokulSales, 52000);
assert.strictEqual(m.kaaviyaSales, 8000.5);
assert.strictEqual(m.nishaSales, 0);
assert.strictEqual(m.schemeConversionsActual, 80.23);
assert.strictEqual(m.monthlySchemeActual, 10000);
assert.strictEqual(m.gokulGold, 80.23);
assert.strictEqual(m.nishaSchemes, 10000);
assert.deepStrictEqual(monthFields(recs, 2020, 1, slotOf), {}, 'a month with nothing is left alone');
// From December 2026 an empty month is recorded as zero (stale numbers go).
const empty = monthFields(recs, 2027, 3, slotOf);
assert.strictEqual(empty.totalSalesActual, 0);
assert.strictEqual(empty.salesOrdersActual, 0);
assert.strictEqual(empty.monthlySchemeActual, 0);
assert.strictEqual(empty.gokulGold, 0);

const d = dayFields(recs, '2026-12-09');
assert.strictEqual(d.count, 2);
assert.strictEqual(d.value, 60000.5);
assert.strictEqual(d.depositGrams, 80.23);
assert.strictEqual(d.people[0].name, 'Gokul');
assert.strictEqual(dayFields(recs, '2026-12-08').value, 30000);

// Server times with a zone are read in India time.
assert.deepStrictEqual(localParts('2026-11-30T20:00:00.000Z'), { y: 2026, m: 12, d: 1 });
assert.deepStrictEqual(localParts('2026-12-09T00:00:00.000'), { y: 2026, m: 12, d: 9 });

// A sale moved from one day to another touches both.
const t = touched({ billDate: '2026-11-30T00:00:00.000' }, { billDate: '2026-12-02T00:00:00.000' }, 'sale');
assert.deepStrictEqual(t.months, [{ y: 2026, m: 11 }, { y: 2026, m: 12 }]);
assert.deepStrictEqual(t.days, ['2026-11-30', '2026-12-02']);
assert.deepStrictEqual(touched(null, leads[1], 'lead').days, ['2026-12-08']);
// Connected to-dos: counted once finished, on the day the last step was.
const { scoreKeysOf, workflowFinishedAt, workflowCounts, channelFields } = _test;
const step = (who, at, extra = {}) => ({ assignees: [who], doneBy: { [who]: at }, needsPhoto: false, ...extra });
const reel = {
  templateKey: 'product_reel', stepCount: 2,
  steps: { 0: step('1', '2026-12-08T10:00:00.000'), 1: step('2', '2026-12-09T15:30:00.000') },
};
assert.strictEqual(workflowFinishedAt(reel), '2026-12-09T15:30:00.000');
const half = { ...reel, steps: { 0: reel.steps[0], 1: { assignees: ['2', '3'], doneBy: { 2: 'x' }, needsPhoto: false } } };
assert.strictEqual(workflowFinishedAt(half), null, 'not everyone done');
const noPhoto = { ...reel, steps: { 0: reel.steps[0], 1: { assignees: ['2'], doneBy: { 2: '2026-12-09T10:00:00.000' }, type: 'work' } } };
assert.strictEqual(workflowFinishedAt(noPhoto), null, 'a work step needs its photo');
const unchecked = { ...reel, steps: { 0: reel.steps[0], 1: step('2', '2026-12-09T10:00:00.000', { checkers: ['9'] }) } };
assert.strictEqual(workflowFinishedAt(unchecked), null, 'waiting for the check');
const listing = {
  templateKey: 'website_listing', brand: 'Vadivam', platforms: ['Website', 'Meta', 'Pinterest'],
  steps: [step('1', '2026-12-09T11:00:00.000')],
};
assert.deepStrictEqual(scoreKeysOf(listing), ['listing.website', 'listing.meta', 'listing.pinterest', 'listing.websiteVadivam']);
assert.deepStrictEqual(scoreKeysOf({ templateKey: 'website_listing' }), ['listing.website'], 'older listings: website');
// Since v1.5.35 WhatsApp, blogs and Google are typed on the daily scorecard,
// so their to-dos no longer count by themselves.
assert.deepStrictEqual(scoreKeysOf({ templateKey: 'whatsapp_assets' }), [], 'WhatsApp is typed, not counted');
assert.deepStrictEqual(scoreKeysOf({ templateKey: 'blog' }), [], 'blogs are typed, not counted');
const wa = { templateKey: 'whatsapp_assets', steps: [step('1', '2026-12-07T09:00:00.000')] };
const day9 = workflowCounts([reel, listing, wa, half], (at) => String(at).startsWith('2026-12-09'));
assert.strictEqual(day9['instagram.productReel'], 1);
assert.strictEqual(day9['listing.pinterest'], 1);
assert.strictEqual(day9['whatsapp.stories'], 0);
assert.strictEqual(day9['google.blog'], 0, 'every item is written, zeros too');

// The month: a published day counts typed or app, whichever is more; the
// month never less than the app counted. Pinterest typed under Other Social
// Media on an older day still counts.
const days = [
  { day: 9, status: 'published', channels: [
    { key: 'instagram', items: [{ key: 'productReel', done: 0 }] },
    { key: 'otherSocial', items: [{ key: 'pinterest', done: 2 }] },
  ] },
  { day: 8, status: 'draft', channels: [{ key: 'instagram', items: [{ key: 'productReel', done: 5 }] }] },
];
const f = channelFields([reel, listing, wa], days, { webVadivamListingActual: 0 }, 2026, 12);
assert.strictEqual(f.instaProductReelActual, 1, 'app count on the published day; drafts do not count');
assert.strictEqual(f.osmPinterestActual, 2, 'typed 2 beats app 1');
assert.strictEqual(f.metaListingActual, 1);
assert.strictEqual(f.waStoriesActual ?? 0, 0, 'WhatsApp is typed on the scorecard: the to-do does not count it');
assert.strictEqual(f.webMnListingActual, 1, 'the published day counted the Vadivam website listing too');
assert.strictEqual(f.webVadivamListingActual, 1);
// No published day: never less than what is stored.
assert.strictEqual(channelFields([], [], { instaStoriesActual: 6 }, 2026, 12).instaStoriesActual, 6);
console.log('scorecard_sales ok');

// A bill with two products is one order; its values add up.
{
  const two = records([
    { handledById: '6', handledByName: 'Gokul', saleValue: 1000, billDate: '2026-12-09T00:00:00.000', billNo: '77', brand: 'MN Jewel Park', billKey: 'MN Jewel Park|77' },
    { handledById: '6', handledByName: 'Gokul', saleValue: 500, billDate: '2026-12-09T00:00:00.000', billNo: '77', brand: 'MN Jewel Park', billKey: 'MN Jewel Park|77' },
    { handledById: '6', handledByName: 'Gokul', saleValue: 200, billDate: '2026-12-09T00:00:00.000', billNo: '77', brand: 'Vadivam' },
  ], [], []);
  const mf = monthFields(two, 2026, 12, {});
  assert.equal(mf.salesOrdersActual, 2);
  assert.equal(mf.totalSalesActual, 1700);
  const df = dayFields(two, '2026-12-09');
  assert.equal(df.count, 2);
  assert.equal(df.people[0].sales, 2);
  assert.equal(df.people[0].value, 1700);
  assert.equal(df.people[0]._b, undefined);
  console.log('bills ok');
}
