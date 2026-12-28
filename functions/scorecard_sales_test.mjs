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
// v1.5.46: the Google Blog to-do (OTM assets -> AC) counts again.
assert.deepStrictEqual(scoreKeysOf({ templateKey: 'blog' }), ['google.blog'], 'a finished blog to-do counts');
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
// Nothing counted: zero, not an old stored number (undone work goes down).
assert.strictEqual(channelFields([], [], { instaStoriesActual: 6 }, 2026, 12).instaStoriesActual, 0);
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

// v1.5.46: each sales person's slot without a roleCode (as the app works it
// out), and numbers typed for the month keep counting new records.
{
  const { salesRoleOf, addExtras } = _test;
  assert.equal(salesRoleOf({ roleCode: 'OS2' }), 'OS2');
  assert.equal(salesRoleOf({ roleCode: 'OTM' }), '');
  assert.equal(salesRoleOf({ role: 'employee', email: 'gokulakrishnanosh@mnj.com', empId: '6' }), 'OSH');
  assert.equal(salesRoleOf({ role: 'employee', email: 'kaaviyaos1@mnj.com', empId: '65' }), 'OS1');
  assert.equal(salesRoleOf({ role: 'employee', email: 'nishaos2@mnj.com', empId: '67' }), 'OS2');
  assert.equal(salesRoleOf({ role: 'employee', email: 'aashaece@mnj.com', empId: '73' }), 'ECE');
  assert.equal(salesRoleOf({ role: 'Online Sale Person 2 (OS2)', email: 'x@mnj.com', empId: '99' }), 'OS2');
  assert.equal(salesRoleOf({ role: 'Receptionist', email: 'reception@mnj.com', empId: '98' }), '');
  assert.equal(salesRoleOf({ role: 'Assistant Photographer', email: 'mithraassvpe@mnj.com', empId: '33' }), '');

  // ₹16,000 typed (stored whole, before extras); the app counts ₹2,000.
  let fields = { monthlySchemeActual: 2000, nishaSchemes: 2000, totalSalesActual: 500 };
  let t = addExtras(fields, { monthlySchemeActual: 16000 }, ['monthlySchemeActual', 'waStoriesActual']);
  assert.equal(fields.monthlySchemeActual, 16000, 'what was typed is still shown');
  assert.deepEqual(t.extras, { monthlySchemeActual: 14000 });
  assert.deepEqual([...t.keep], ['waStoriesActual'], 'not in this change: left alone');
  assert.equal(fields.nishaSchemes, 2000);
  // Another joining (₹3,000): it adds up.
  fields = { monthlySchemeActual: 5000 };
  t = addExtras(fields, { monthlySchemeActual: 16000, appExtras: t.extras }, [...t.keep]);
  assert.equal(fields.monthlySchemeActual, 19000);
  // Orders stay whole numbers and never go below 0.
  fields = { salesOrdersActual: 3, schemeConversionsActual: 1.0004 };
  addExtras(fields, { appExtras: { salesOrdersActual: -5, schemeConversionsActual: 0.0002 } }, []);
  assert.equal(fields.salesOrdersActual, 0);
  assert.equal(fields.schemeConversionsActual, 1.001);
  console.log('extras and slots ok');
}

// v1.5.46: the channel to-dos and the OTM's daily duties count.
{
  const { dutyEntry, CHANNEL_TODOS } = _test;
  assert.equal(Object.keys(CHANNEL_TODOS).length, 9);
  assert.deepStrictEqual(scoreKeysOf({ templateKey: 'shorts' }), ['otherSocial.shorts']);
  assert.deepStrictEqual(scoreKeysOf({ templateKey: 'wa_campaign' }), ['whatsapp.campaign']);
  const done = { status: 'completed', forDate: '2026-12-18' };
  assert.deepStrictEqual(dutyEntry('DUTY-konar-push-2026-12-18-1100AM', done),
    { kind: 'duty', key: 'mobileApp.notification', n: 1, at: '2026-12-18T12:00:00' });
  assert.equal(dutyEntry('DUTY-konar-x-2026-12-18-1100AM', { ...done, status: 'pending' }), null, 'not done yet');
  assert.equal(dutyEntry('DUTY-abc-2026-12-18-1100AM', done), null, 'other duties do not count');
  const counts = workflowCounts(
    [dutyEntry('DUTY-konar-linkedin-2026-12-18-1100AM', done), dutyEntry('DUTY-konar-x-2026-12-18-1100AM', done)],
    (at) => String(at).startsWith('2026-12-18'));
  assert.equal(counts['otherSocial.linkedin'], 1);
  assert.equal(counts['otherSocial.xpost'], 1);
  assert.deepStrictEqual(touched(null, dutyEntry('DUTY-konar-x-2026-12-18-1100AM', done), 'duty'),
    { months: [{ y: 2026, m: 12 }], days: ['2026-12-18'] });
  // v1.5.49: every online duty counts its number (push 3 a day, and past it),
  // campaigns too; the connected to-do types they replaced stop counting from 19 Dec.
  {
    const SCORE_DUTIES = _test.SCORE_DUTIES;
    assert.equal(Object.keys(SCORE_DUTIES).length, 16);
    const push = dutyEntry('DUTY-konar-push-2026-12-19-1100AM', { status: 'completed', doneCount: 4, forDate: '2026-12-19' });
    assert.equal(push.n, 4, 'past the target counts too');
    assert.equal(dutyEntry('DUTY-konar-insta-story-2026-12-19-1100AM', { status: 'pending', doneCount: 2, forDate: '2026-12-19' }).n, 2,
      'part of the target counts');
    assert.equal(dutyEntry('DUTY-konar-wa-story-2026-12-19-1100AM', { status: 'pending', forDate: '2026-12-19' }), null);
    assert.equal(dutyEntry('DUTY-konar-web-campaign-2026-12-19-1100AM', { status: 'completed', doneCount: 1, forDate: '2026-12-19' }).key,
      'website.campaign');
    const story = (at) => ({ templateKey: 'stories', createdAt: at, steps: [{ assignees: ['1'], doneBy: { 1: at }, needsPhoto: false }] });
    const g = channelFields([push, story('2026-12-10T10:00:00'), story('2026-12-19T10:00:00')], [], {}, 2026, 12);
    assert.equal(g.appNotificationActual, 4);
    assert.equal(g.instaStoriesActual, 1, 'a story to-do finished from 19 Dec no longer counts');
    const w = channelFields([dutyEntry('DUTY-konar-web-campaign-2026-12-19-1100AM', { status: 'completed', forDate: '2026-12-19' })],
      [], {}, 2026, 12);
    assert.equal(w.webCampaignActual, 1);
    console.log('online duties ok');
  }
  // From 18 Dec a day counts the app's to-dos plus what was typed; blogs are 8 a month.
  const day = { status: 'published', day: 18, channels: [{ key: 'otherSocial', items: [{ key: 'xpost', done: 1 }] }] };
  const f = channelFields(
    [dutyEntry('DUTY-konar-x-2026-12-18-1100AM', done)], [day], {}, 2026, 12);
  assert.equal(f.osmXPostActual, 2, 'the duty plus one typed');
  assert.equal(f.googleBlogsTarget, 8);
  console.log('channel to-dos and duties ok');
}

// v1.5.54: the month is everything the app counted, on days not published
// yet too, plus what was typed; numbers typed for the month keep moving.
{
  const { dutyEntry, addExtras } = _test;
  const story = (d, n) => dutyEntry(`DUTY-konar-insta-story-2026-12-${d}-1100AM`, { status: 'completed', doneCount: n, forDate: `2026-12-${d}` });
  const day = (d, status, done) => ({ day: d, status, channels: [{ key: 'instagram', items: [{ key: 'stories', done }] }] });
  // 9 Dec typed 4; 18 Dec a draft; 19 Dec no scorecard; 20 Dec published, 1 typed on top.
  const work = [story(18, 1), story(19, 3), story(20, 3)];
  const days = [day(9, 'published', 4), day(18, 'draft', 3), day(20, 'published', 1)];
  const count = channelFields(work, days, {}, 2026, 12);
  assert.equal(count.instaStoriesActual, 4 + 1 + 3 + 3 + 1, 'no finished work lost, no draft typing counted');

  // Typed 9 for the month long ago: the count is past it, so the count shows.
  let f = { ...count };
  let t = addExtras(f, { instaStoriesActual: 9 }, ['instaStoriesActual', 'instaStoriesTarget']);
  assert.equal(f.instaStoriesActual, 12);
  assert.deepEqual(t.extras, {});
  assert.deepEqual([...t.keep], ['instaStoriesTarget'], 'typed targets stay typed');
  // Typed 15: three on top, and new work adds to it.
  f = { ...count };
  t = addExtras(f, { instaStoriesActual: 15 }, ['instaStoriesActual']);
  assert.equal(f.instaStoriesActual, 15);
  f = channelFields([...work, story(21, 2)], days, {}, 2026, 12);
  addExtras(f, { instaStoriesActual: 15, appExtras: t.extras }, [...t.keep]);
  assert.equal(f.instaStoriesActual, 17);
  // The edit form's old rounding (paise) is not a typed number.
  f = { totalSalesActual: 1013302.13, salesOrdersActual: 18, kaaviyaSales: 70144.2, gokulGold: 20.52 };
  t = addExtras(f, { appExtras: { totalSalesActual: -0.13, salesOrdersActual: 2, kaaviyaSales: -0.2, gokulGold: 0.5 } }, []);
  assert.deepEqual(f, { totalSalesActual: 1013302.13, salesOrdersActual: 20, kaaviyaSales: 70144.2, gokulGold: 21.02 });
  assert.deepEqual(t.extras, { salesOrdersActual: 2, gokulGold: 0.5 });
  console.log('month totals ok');
}
