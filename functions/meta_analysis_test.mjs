// node functions/meta_analysis_test.mjs   (no network, no real data)
import { createRequire } from 'module';
const require = createRequire(import.meta.url);
const assert = require('assert');
const { readAnalysis, actionsOf, groupBy } = require('./meta_analysis.js');
const { maySeeAnalysis } = require('./meta_insights.js')._test;

assert.deepEqual(actionsOf({
  actions: [{ action_type: 'link_click', value: '7' }, { action_type: 'purchase', value: '2' }, { action_type: 'omni_purchase', value: '2' }, { action_type: 'post', value: '9' }],
  action_values: [{ action_type: 'purchase', value: '5000.5' }],
}), { linkClicks: 7, purchases: 2, purchaseValue: 5000.5 }, 'a purchase counts once');
assert.deepEqual(groupBy([{ age: '25-34', spend: '1.5', clicks: '1' }, { age: '25-34', spend: '2', clicks: '1' }, { age: '65+', spend: '0' }], 'age'),
  [{ k: '25-34', spend: 3.5, reach: 0, clicks: 2 }]);

const TOKEN = 'EAA' + 'x'.repeat(40);
const store = { '2026_11': { old: true } };
const db = { collection: (c) => ({ doc: (id) => ({
  get: async () => (c === 'users' ? { exists: id in users, get: (k) => users[id][k] } : { exists: id in store }),
  set: async (d, { mergeFields }) => { store[id] = store[id] || {}; for (const f of mergeFields) store[id][f] = d[f]; },
}) }) };
const users = { 'ceo@x': { roleType: 'ceo' }, 'otm@x': { roleType: 'team_lead', roleCode: 'OTM' }, 'hr@x': { roleType: 'hr' }, 'os1@x': { roleType: 'employee', roleCode: 'OS1' } };
const as = (email) => maySeeAnalysis(db, email && { token: { email } });
assert.deepEqual([await as('ceo@x'), await as('OTM@x'), await as('hr@x'), await as('os1@x'), await as('gone@x'), await as(null)],
  [true, true, false, false, false, false]);

let adsDown = false;
let noPostInsights = false;
const fetcher = async (url, opt) => {
  assert.ok(!url.includes(TOKEN)); assert.equal(opt.method, undefined, 'only reads');
  const p = decodeURIComponent(url.split('v27.0/')[1]);
  const json = (b, ok = true) => ({ ok, status: ok ? 200 : 400, json: async () => b });
  if (p.startsWith('me/accounts')) return json({ data: [{ name: 'MN', followers_count: 9, link: 'fb', instagram_business_account: { id: 'IG1', username: 'mn_jewelpark' } }] });
  if (p.startsWith('me/adaccounts')) return adsDown ? json({ error: { message: `Down ${TOKEN}` } }, false) : json({ data: [{ id: 'act_1' }] });
  if (p.startsWith('IG1?')) return json({ username: 'mn_jewelpark', followers_count: 100 });
  if (p.startsWith('IG1/media')) {
    if (noPostInsights && p.includes('insights')) return json({ error: { message: 'no' } }, false);
    return json({ data: [
      { id: '1', media_type: 'VIDEO', media_product_type: 'REELS', timestamp: '2026-12-30T01:00:00+0000', like_count: 5, media_url: 'clip.mp4', thumbnail_url: 'pic.jpg', caption: 'a\n\nb',
        ...(p.includes('insights') ? { insights: { data: [{ name: 'reach', values: [{ value: 50 }] }] } } : {}) },
      { id: '2', media_type: 'IMAGE', timestamp: '2026-11-20T01:00:00+0000' }] });
  }
  if (p.startsWith('IG1/insights')) {
    const q = new URLSearchParams(p.split('?')[1]);
    if (q.get('since')) assert.ok(q.get('until') - q.get('since') <= 30 * 86400, 'never more than 30 days');
    if (p.includes('demographics')) return json({ error: { message: 'too few followers' } }, false);
    if (p.includes('total_value')) return json({ data: q.get('metric').split(',').map((name) => ({ name, total_value: { value: 10 } })) });
    return json({ data: [{ values: [{ value: 3, end_time: '2026-12-05T08:00:00+0000' }] }] });
  }
  if (p.startsWith('act_1?')) return json({ name: 'MN', account_status: 1, currency: 'INR', amount_spent: '48173218', spend_cap: '48173218', balance: '1932' });
  if (p.startsWith('act_1/campaigns')) return json({ data: [
    { id: 'C1', name: 'On', effective_status: 'ACTIVE' }, { id: 'C2', name: 'Quiet', effective_status: 'ACTIVE', daily_budget: '35000' },
    { id: 'C3', name: 'Off', effective_status: 'PAUSED' }, { id: 'C4', name: 'Old', effective_status: 'ACTIVE', stop_time: '2025-01-01T00:00:00+0000' }] });
  if (p.startsWith('act_1/adsets')) return json({ data: [{ campaign_id: 'C1', daily_budget: '10000' }, { campaign_id: 'C1', daily_budget: '20000' }] });
  if (p.startsWith('act_1/ads?')) return json({ data: [{ id: 'A1', effective_status: 'ACTIVE', creative: { thumbnail_url: 'ad.jpg' } }] });
  if (p.includes('level=campaign')) {
    if (p.includes('"since":"2026-12-01"')) return json({ data: [{ campaign_id: 'C1', campaign_name: 'On', spend: '20' }, { campaign_id: 'C3', campaign_name: 'Off', spend: '50' }] });
    return json({ data: [{ campaign_id: 'C1', spend: '4', clicks: '2' }] });
  }
  if (p.includes('level=ad')) return json({ data: [{ ad_id: 'A1', ad_name: 'Ad', campaign_name: 'On', spend: '20' }] });
  if (p.includes('time_increment')) return json({ data: [{ date_start: '2026-12-01', spend: '2.5', clicks: '1' }] });
  if (p.startsWith('act_1/insights')) return json({ data: [{ spend: '70', reach: '9' }] });
  throw new Error(`unexpected ${p}`);
};
const now = Date.parse('2026-12-31T12:00:00Z');
let done = await readAnalysis(db, TOKEN, { now, fetcher, older: true });
assert.deepEqual(done.map((x) => x.id), ['2026_12', '2026_10'], 'one missing month is filled in');
let d = store['2026_12'];
assert.equal(d.mn.posts.length, 1, 'only this month');
assert.deepEqual([d.mn.posts[0].kind, d.mn.posts[0].thumb, d.mn.posts[0].caption, d.mn.posts[0].reach], ['Reel', 'pic.jpg', 'a b', 50]);
assert.equal(d.mn.totals.reach, 10, 'people are never added up');
assert.equal(d.mn.totals.views, 30, 'three windows');
assert.deepEqual(d.mn.ages, []);
assert.match(d.errors.vadivam, /does not cover/);
assert.deepEqual(d.ads.campaigns.map((c) => [c.name, c.state, c.perDay, c.today]), [['On', 'running', 300, 4], ['Quiet', 'idle', 350, 0], ['Off', 'paused', 0, 0]]);
assert.deepEqual([d.ads.account.spentEver, d.ads.account.limit, d.ads.account.due], [481732.18, 481732.18, 19.32]);
assert.deepEqual([d.ads.ads[0].thumb, d.ads.ads[0].on], ['ad.jpg', true]);
assert.equal(store['2026_10'].mn.followers, undefined, "today's followers are not an earlier month's");
assert.ok(store['2026_10'].ads.campaigns.every((c) => c.state === 'ended'));

// Ads cannot be read: last numbers stay, the token is not in the reason.
adsDown = true; noPostInsights = true;
done = await readAnalysis(db, TOKEN, { now: now + 3600e3, fetcher });
d = store['2026_12'];
assert.equal(d.ads.totals.spend, 70);
assert.match(d.errors.ads, /Down \[token\]/);
assert.equal(d.mn.posts[0].likes, 5, 'posts still show without results');
assert.equal(d.mn.posts[0].reach, undefined);
console.log('meta analysis ok');
