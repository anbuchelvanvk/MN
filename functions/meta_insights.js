// What Instagram and Meta ads themselves say about the month, for the
// Monthly Scorecard: posts, stories and followers of both brands, and the ad
// account's spend and campaigns. Read-only: nothing is ever changed in Meta.
//
// metaInsights runs every 4 hours (a story can only be read while it is live,
// 24 hours) and writes meta_insights/{year}_{month}. The team's own numbers on
// the scorecard are never touched. The access token is the secret
// META_ACCESS_TOKEN; it goes only to Meta, in a header.
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { defineSecret } = require('firebase-functions/params');
const { getFirestore } = require('firebase-admin/firestore');

const META_ACCESS_TOKEN = defineSecret('META_ACCESS_TOKEN');
const { API_BRANDS: BRANDS, DAY, monthOf, monthsToRead, isoDay, reader, rows } = require('./meta_read');
const { readAnalysis } = require('./meta_analysis');

/** Posts by kind. */
function countPosts(media, month) {
  const n = { reels: 0, carousels: 0, photos: 0, videos: 0 };
  for (const x of media) {
    const at = Date.parse(x.timestamp);
    if (!(at >= month.start && at < month.end)) continue;
    if (x.media_product_type === 'REELS') n.reels++;
    else if (x.media_type === 'CAROUSEL_ALBUM') n.carousels++;
    else if (x.media_type === 'VIDEO') n.videos++;
    else n.photos++;
  }
  return n;
}

async function readBrand(get, ig, month, now) {
  // Newest first; a pinned older post may come early, so only a whole month
  // before the start ends the list.
  const media = await rows(get, `${ig.id}/media?fields=media_type,media_product_type,timestamp&limit=100`,
    (x) => Date.parse(x.timestamp) < month.start - 31 * DAY);
  const out = { username: ig.username, ...countPosts(media, month) };
  // New and lost followers, at most 15 days a request (Meta allows 30).
  let [gained, lost] = [0, 0];
  const until = Math.min(now, month.end);
  for (let from = month.start; from < until; from += 15 * DAY) {
    const to = Math.min(from + 15 * DAY, until);
    const r = await get(`${ig.id}/insights?metric=follows_and_unfollows&period=day&metric_type=total_value` +
      `&breakdown=follow_type&since=${Math.floor(from / 1000)}&until=${Math.floor(to / 1000)}`);
    for (const x of r.data?.[0]?.total_value?.breakdowns?.[0]?.results || []) {
      if (x.dimension_values?.[0] === 'FOLLOWER') gained += Number(x.value) || 0;
      if (x.dimension_values?.[0] === 'NON_FOLLOWER') lost += Number(x.value) || 0;
    }
  }
  out.newFollowers = gained;
  out.lostFollowers = lost;
  if (month.current) out.followers = Number(ig.followers_count) || 0;
  // Live stories, by id: merged with the ones seen earlier in the month.
  const live = await rows(get, `${ig.id}/stories?fields=id,timestamp&limit=100`);
  out.stories = Object.fromEntries(live
    .filter((s) => Date.parse(s.timestamp) >= month.start && Date.parse(s.timestamp) < month.end)
    .map((s) => [String(s.id), s.timestamp]));
  return out;
}

async function readAds(get, month, now) {
  const account = (await rows(get, 'me/adaccounts?fields=id,name&limit=50'))[0];
  if (!account) throw new Error('No ad account for this token');
  const range = (from, to) => `time_range=${encodeURIComponent(JSON.stringify({ since: isoDay(from), until: isoDay(to) }))}`;
  const last = Math.min(now, month.end - 1);
  const [total, byCampaign, recent, campaigns] = await Promise.all([
    get(`${account.id}/insights?fields=spend,reach,impressions,clicks&${range(month.start, last)}`),
    rows(get, `${account.id}/insights?level=campaign&fields=campaign_id,campaign_name,spend,clicks&limit=200&${range(month.start, last)}`),
    rows(get, `${account.id}/insights?level=campaign&fields=campaign_id,spend&limit=200&${range(now - 2 * DAY, now)}`),
    rows(get, `${account.id}/campaigns?fields=id,name,effective_status&limit=200`),
  ]);
  const on = new Set(campaigns.filter((c) => c.effective_status === 'ACTIVE').map((c) => c.id));
  const spending = new Set(recent.filter((r) => Number(r.spend) > 0).map((r) => r.campaign_id));
  const t = total.data?.[0] || {};
  return {
    account: account.name,
    spend: Number(t.spend) || 0,
    reach: Number(t.reach) || 0,
    impressions: Number(t.impressions) || 0,
    clicks: Number(t.clicks) || 0,
    // Running: switched on and spent something in the last three days.
    campaigns: byCampaign.filter((c) => Number(c.spend) > 0)
      .map((c) => ({
        name: String(c.campaign_name || ''), spend: Number(c.spend) || 0, clicks: Number(c.clicks) || 0,
        running: month.current && on.has(c.campaign_id) && spending.has(c.campaign_id),
      }))
      .sort((a, b) => b.spend - a.spend),
  };
}

/** Reads Meta and stores the month(s). A part that fails keeps its last
 * numbers and says why; the others are still updated. */
async function readMeta(db, token, { now = Date.now(), fetcher } = {}) {
  const get = reader(token, fetcher);
  const done = [];
  for (const month of monthsToRead(now)) {
    const doc = { year: month.y, month: month.m, checkedAt: new Date(now).toISOString(), errors: {} };
    const attempt = async (key, work) => {
      try {
        doc[key] = { ...(await work()), updatedAt: doc.checkedAt };
      } catch (e) {
        doc.errors[key] = String(e.message || e).slice(0, 200);
      }
    };
    let accounts = [];
    try {
      const pages = await rows(get, 'me/accounts?fields=id,instagram_business_account{id,username,followers_count}&limit=100');
      accounts = pages.map((p) => p.instagram_business_account).filter(Boolean);
    } catch (e) {
      doc.errors.instagram = String(e.message || e).slice(0, 200);
    }
    await Promise.all([
      ...(doc.errors.instagram ? [] : Object.entries(BRANDS).map(([key, name]) => attempt(key, async () => {
        const ig = accounts.find((a) => a.username === name);
        if (!ig) throw new Error(`The token does not cover @${name}`);
        return readBrand(get, ig, month, now);
      }))),
      attempt('ads', () => readAds(get, month, now)),
    ]);
    const ref = db.collection('meta_insights').doc(month.id);
    const errors = doc.errors;
    // Stories seen before stay (merged by id); the errors are this run's.
    await ref.set(doc, { merge: true });
    await ref.update({ errors });
    done.push({ id: month.id, errors });
  }
  return done;
}

exports.metaInsights = onSchedule(
  {
    schedule: '20 3,7,11,15,19,23 * * *', timeZone: 'Asia/Kolkata', region: 'asia-south1',
    timeoutSeconds: 300, memory: '512MiB', secrets: [META_ACCESS_TOKEN],
  },
  async () => {
    const db = getFirestore();
    const token = META_ACCESS_TOKEN.value().trim();
    report('Meta insights', await readMeta(db, token));
    report('Meta analysis', await readAnalysis(db, token, { older: true }));
  },
);

function report(what, done) {
  for (const r of done) {
    if (Object.keys(r.errors).length) console.error(what, r.id, JSON.stringify(r.errors));
    else console.log(what, r.id, 'ok');
  }
}

/** The CEO or the OTM, by what is saved on users/{email}. */
async function maySeeAnalysis(db, auth) {
  const email = String(auth?.token?.email || '').trim().toLowerCase();
  if (!email) return false;
  const u = await db.collection('users').doc(email).get();
  if (!u.exists) return false;
  return String(u.get('roleType') || '').toLowerCase() === 'ceo' || String(u.get('roleCode') || '').toUpperCase() === 'OTM';
}

/** Refresh on the Meta Analysis page: reads Meta now, at most once in five
 * minutes (Meta limits how often it may be asked). */
exports.refreshMetaAnalysis = onCall(
  { region: 'asia-south1', timeoutSeconds: 120, memory: '512MiB', secrets: [META_ACCESS_TOKEN] },
  async (req) => {
    const db = getFirestore();
    if (!(await maySeeAnalysis(db, req.auth))) {
      throw new HttpsError('permission-denied', 'Only the CEO and the OTM can do this.');
    }
    const [month] = monthsToRead(Date.now());
    const had = await db.collection('meta_analysis').doc(month.id).get();
    if (had.exists && Date.now() - Date.parse(had.get('checkedAt')) < 5 * 60 * 1000) return { ok: true, fresh: true };
    const done = await readAnalysis(db, META_ACCESS_TOKEN.value().trim());
    report('Meta analysis (asked)', done);
    return { ok: true, fresh: false };
  },
);
exports._test = { monthsToRead, countPosts, readMeta, monthOf, maySeeAnalysis };
