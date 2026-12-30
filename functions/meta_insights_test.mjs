// node functions/meta_insights_test.mjs   (no network, no real data)
import { createRequire } from 'module';
const require = createRequire(import.meta.url);
const assert = require('assert');
const { monthsToRead, readMeta } = require('./meta_insights.js')._test;

const TOKEN = 'EAA' + 'x'.repeat(40);
// India time decides the month.
assert.deepEqual(monthsToRead(Date.parse('2026-12-31T19:00:00Z')).map((m) => m.id), ['2027_1', '2026_12']);
assert.deepEqual(monthsToRead(Date.parse('2026-12-31T18:00:00Z')).map((m) => m.id), ['2026_12']);

// A stand-in database with Firestore's deep merge.
const store = {};
const merge = (a, b) => { for (const [k, v] of Object.entries(b)) a[k] = v && typeof v === 'object' && !Array.isArray(v) ? merge(a[k] || {}, v) : v; return a; };
const db = { collection: () => ({ doc: (id) => ({
  set: async (d) => { store[id] = merge(store[id] || {}, structuredClone(d)); },
  update: async (d) => { Object.assign(store[id], d); },
}) }) };

let stories = ['S1', 'S2'];
let adsDown = false;
const asked = [];
const fetcher = async (url, opt) => {
  assert.ok(!url.includes(TOKEN), 'the token is never in the address');
  assert.equal(opt.headers.Authorization, `Bearer ${TOKEN}`);
  assert.equal(opt.method, undefined, 'only reads');
  asked.push(url);
  const p = decodeURIComponent(url.split('v27.0/')[1]);
  const json = (b, ok = true) => ({ ok, status: ok ? 200 : 400, json: async () => b });
  if (p.startsWith('me/accounts')) return json({ data: [
    { id: 'P1', instagram_business_account: { id: 'IG1', username: 'mn_jewelpark', followers_count: 100 } }, { id: 'P0' }] });
  if (p.startsWith('me/adaccounts')) return adsDown ? json({ error: { message: `Bad token ${TOKEN}` } }, false) : json({ data: [{ id: 'act_1', name: 'MN' }] });
  if (p.startsWith('IG1/media')) {
    if (p.includes('after=B')) return json({ data: [
      { media_product_type: 'FEED', media_type: 'IMAGE', timestamp: '2026-11-30T18:31:00+0000' }, // 1 Dec, 12:01 am India
      { media_product_type: 'FEED', media_type: 'IMAGE', timestamp: '2026-11-30T18:29:00+0000' }, // 30 Nov
      { media_product_type: 'REELS', media_type: 'VIDEO', timestamp: '2026-10-01T00:00:00+0000' }], paging: { next: 'x', cursors: { after: 'C' } } });
    assert.ok(!p.includes('after=C'), 'stops once well before the month');
    return json({ data: [
      { media_product_type: 'REELS', media_type: 'VIDEO', timestamp: '2026-12-20T10:00:00+0000' },
      { media_product_type: 'FEED', media_type: 'CAROUSEL_ALBUM', timestamp: '2026-12-19T10:00:00+0000' }],
    paging: { next: 'x', cursors: { after: 'B' } } });
  }
  if (p.startsWith('IG1/insights')) return json({ data: [{ total_value: { breakdowns: [{ results: [
    { dimension_values: ['FOLLOWER'], value: 10 }, { dimension_values: ['NON_FOLLOWER'], value: 4 }] }] } }] });
  if (p.startsWith('IG1/stories')) return json({ data: stories.map((id) => ({ id, timestamp: '2026-12-20T09:00:00+0000' })) });
  if (p.startsWith('act_1/campaigns')) return json({ data: [
    { id: 'C1', name: 'A', effective_status: 'ACTIVE' }, { id: 'C2', name: 'B', effective_status: 'ACTIVE' }, { id: 'C3', name: 'C', effective_status: 'PAUSED' }] });
  if (p.includes('level=campaign') && p.includes('2026-12-01')) return json({ data: [
    { campaign_id: 'C3', campaign_name: 'C', spend: '5', clicks: '1' }, { campaign_id: 'C1', campaign_name: 'A', spend: '20.5', clicks: '7' },
    { campaign_id: 'C2', campaign_name: 'B', spend: '9', clicks: '2' }] });
  if (p.includes('level=campaign')) return json({ data: [{ campaign_id: 'C1', spend: '3' }, { campaign_id: 'C3', spend: '1' }] });
  if (p.startsWith('act_1/insights')) return json({ data: [{ spend: '34.5', reach: '900', impressions: '1000', clicks: '10' }] });
  throw new Error(`unexpected ${p}`);
};
const now = Date.parse('2026-12-20T12:00:00Z');
await readMeta(db, TOKEN, { now, fetcher });
let d = store['2026_12'];
assert.equal(d.mn.reels, 1);
assert.equal(d.mn.carousels, 1);
assert.equal(d.mn.photos, 1, 'a minute past midnight in India is December');
assert.equal(d.mn.followers, 100);
assert.equal(d.mn.newFollowers, 20, 'two parts of the month added up');
assert.equal(d.mn.lostFollowers, 8);
assert.equal(Object.keys(d.mn.stories).length, 2);
assert.equal(d.ads.spend, 34.5);
assert.deepEqual(d.ads.campaigns.map((c) => [c.name, c.running]), [['A', true], ['B', false], ['C', false]]);
assert.ok(d.errors.vadivam.includes('@vadivam_mn'), 'one brand missing does not stop the rest');

// Later: the old stories are gone from Instagram but stay counted; ads fail.
stories = ['S2', 'S3'];
adsDown = true;
await readMeta(db, TOKEN, { now: now + 4 * 3600 * 1000, fetcher });
d = store['2026_12'];
assert.deepEqual(Object.keys(d.mn.stories).sort(), ['S1', 'S2', 'S3']);
assert.equal(d.ads.spend, 34.5, 'the last good numbers stay');
assert.ok(d.errors.ads && !JSON.stringify(store).includes(TOKEN), 'the reason, without the token');
console.log('meta insights ok');
