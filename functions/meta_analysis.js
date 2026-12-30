// The Meta Analysis page (CEO and OTM only): both Instagram accounts and
// their Facebook pages, every post of the month with its results, the
// followers' ages and cities, and the ad account: running campaigns with
// their budgets, every ad with its picture, and who and where the money
// reached. Read-only: nothing is ever changed in Meta.
//
// Written to meta_analysis/{year}_{month} with every 4-hourly metaInsights
// run (which also fills in one missing earlier month at a time, five back),
// and when someone taps Refresh (refreshMetaAnalysis).
const { API_BRANDS, DAY, monthOf, monthsToRead, isoDay, reader, rows } = require('./meta_read');

const num = (v) => Number(v) || 0;
const round = (v, d = 2) => Math.round(num(v) * 10 ** d) / 10 ** d;
const say = (e) => String((e && e.message) || e).slice(0, 200);

/** Meta's long list of actions, down to the ones that matter to a shop. */
const ACTIONS = {
  linkClicks: ['link_click'],
  landing: ['landing_page_view', 'omni_landing_page_view'],
  messages: ['onsite_conversion.messaging_conversation_started_7d'],
  leads: ['lead'],
  carts: ['add_to_cart', 'omni_add_to_cart'],
  checkouts: ['initiate_checkout', 'omni_initiated_checkout'],
  purchases: ['purchase', 'omni_purchase'],
  engagement: ['post_engagement'],
  videoViews: ['video_view'],
};
function actionsOf(row) {
  const pick = (list, names) => {
    for (const n of names) {
      const hit = (list || []).find((a) => a.action_type === n);
      if (hit) return round(hit.value);
    }
    return 0;
  };
  const out = {};
  for (const [key, names] of Object.entries(ACTIONS)) {
    const v = pick(row.actions, names);
    if (v) out[key] = v;
  }
  const value = pick(row.action_values, ACTIONS.purchases);
  if (value) out.purchaseValue = value;
  return out;
}

const numbersOf = (r) => ({
  spend: round(r.spend), reach: num(r.reach), impressions: num(r.impressions), clicks: num(r.clicks),
  ctr: round(r.ctr), cpc: round(r.cpc), cpm: round(r.cpm), frequency: round(r.frequency), ...actionsOf(r),
});
const NUMBERS = 'spend,reach,impressions,clicks,ctr,cpc,cpm,frequency,actions,action_values';

/** [{k, spend, reach, clicks}] added up by one or more breakdown fields. */
function groupBy(list, key) {
  const by = {};
  for (const r of list) {
    const k = String(r[key] || 'unknown');
    by[k] = by[k] || { k, spend: 0, reach: 0, clicks: 0 };
    by[k].spend += num(r.spend);
    by[k].reach += num(r.reach);
    by[k].clicks += num(r.clicks);
  }
  return Object.values(by).map((r) => ({ ...r, spend: round(r.spend) }))
    .filter((r) => r.spend > 0 || r.clicks > 0).sort((a, b) => b.spend - a.spend);
}

function kindOf(x) {
  if (x.media_product_type === 'REELS') return 'Reel';
  if (x.media_type === 'CAROUSEL_ALBUM') return 'Carousel';
  return x.media_type === 'VIDEO' ? 'Video' : 'Photo';
}

async function readPosts(get, id, month) {
  const fields = 'id,caption,media_type,media_product_type,permalink,thumbnail_url,media_url,timestamp,like_count,comments_count';
  const old = (x) => Date.parse(x.timestamp) < month.start - 31 * DAY;
  const path = (f) => `${id}/media?limit=50&fields=${f}`;
  let list;
  try {
    list = await rows(get, path(`${fields},insights.metric(reach,views,saved,shares)`), old);
  } catch (_) {
    // One post without results (made before the business account, say) fails
    // the whole list: likes and comments still show.
    list = await rows(get, path(fields), old);
  }
  return list.filter((x) => Date.parse(x.timestamp) >= month.start && Date.parse(x.timestamp) < month.end)
    .slice(0, 200)
    .map((x) => {
      const ins = Object.fromEntries((x.insights?.data || []).map((m) => [m.name, num(m.values?.[0]?.value)]));
      return {
        id: String(x.id), kind: kindOf(x), at: x.timestamp, link: x.permalink || '',
        caption: String(x.caption || '').replace(/\s+/g, ' ').trim().slice(0, 160),
        thumb: x.thumbnail_url || (x.media_type === 'VIDEO' ? '' : x.media_url || ''),
        likes: num(x.like_count), comments: num(x.comments_count),
        ...(x.insights ? { reach: num(ins.reach), views: num(ins.views), saves: num(ins.saved), shares: num(ins.shares) } : {}),
      };
    });
}

async function readAccount(get, page, month, now) {
  const id = page.instagram_business_account.id;
  const until = Math.min(now, month.end);
  const sec = (ms) => Math.floor(ms / 1000);
  // Numbers that add up are read 15 days at a time (Meta allows 30).
  const sums = 'views,profile_views,website_clicks,total_interactions,likes,comments,shares,saves,replies';
  const windows = [];
  for (let from = month.start; from < until; from += 15 * DAY) windows.push([from, Math.min(from + 15 * DAY, until)]);
  // Different people cannot be added up: the last 30 days of the month.
  const from30 = Math.max(month.start, until - 30 * DAY);
  const totalsOf = (metrics, from, to) => get(`${id}/insights?metric=${metrics}&period=day&metric_type=total_value` +
    `&since=${sec(from)}&until=${sec(to)}`);
  const [profile, posts, people, daily, ...parts] = await Promise.all([
    get(`${id}?fields=username,name,biography,website,followers_count,follows_count,media_count,profile_picture_url`),
    readPosts(get, id, month),
    totalsOf('reach,accounts_engaged', from30, until),
    Promise.all(windows.map(([a, b]) => get(`${id}/insights?metric=reach&period=day&since=${sec(a)}&until=${sec(b)}`))),
    ...windows.map(([a, b]) => totalsOf(sums, a, b)),
  ]);
  const totals = { days: Math.round((until - from30) / DAY) };
  for (const part of [people, ...parts]) {
    for (const m of part.data || []) totals[m.name] = num(totals[m.name]) + num(m.total_value?.value);
  }
  const byDay = {};
  for (const r of daily) {
    // Meta's day ends at 1:30 pm India time: named after the day it ends on.
    for (const v of r.data?.[0]?.values || []) byDay[isoDay(Date.parse(v.end_time))] = num(v.value);
  }
  const out = {
    username: profile.username, totals, posts,
    daily: Object.entries(byDay).sort().map(([d, v]) => ({ d, v })),
  };
  if (!month.current) return out;
  // As of now: not part of an earlier month.
  Object.assign(out, {
    name: profile.name || '', bio: profile.biography || '', website: profile.website || '',
    picture: profile.profile_picture_url || '', followers: num(profile.followers_count),
    following: num(profile.follows_count), allPosts: num(profile.media_count),
    page: { name: page.name || '', followers: num(page.followers_count), link: page.link || '' },
  });
  // Meta gives followers' ages and cities only from 100 followers up.
  const who = async (by) => {
    try {
      const r = await get(`${id}/insights?metric=follower_demographics&period=lifetime&metric_type=total_value&breakdown=${by}`);
      return (r.data?.[0]?.total_value?.breakdowns?.[0]?.results || [])
        .map((x) => ({ k: String(x.dimension_values?.[0] || ''), n: num(x.value) }));
    } catch (_) {
      return [];
    }
  };
  const [ages, genders, cities] = await Promise.all(['age', 'gender', 'city'].map(who));
  out.ages = ages.sort((a, b) => a.k.localeCompare(b.k));
  out.genders = genders.sort((a, b) => b.n - a.n);
  out.cities = cities.sort((a, b) => b.n - a.n).slice(0, 10);
  return out;
}

async function readAdAccount(get, month, now) {
  const found = (await rows(get, 'me/adaccounts?fields=id&limit=50'))[0];
  if (!found) throw new Error('No ad account for this token');
  const id = found.id;
  const range = (from, to) => `time_range=${encodeURIComponent(JSON.stringify({ since: isoDay(from), until: isoDay(to) }))}`;
  const inMonth = range(month.start, Math.min(now, month.end - 1));
  const insights = (q) => rows(get, `${id}/insights?${q}`);
  const [account, total, daily, byCampaign, byAd, people, platforms, regions, campaigns, adsets, recent, today] = await Promise.all([
    get(`${id}?fields=name,account_status,currency,amount_spent,spend_cap,balance`),
    get(`${id}/insights?fields=${NUMBERS}&${inMonth}`),
    insights(`fields=spend,reach,clicks&time_increment=1&limit=100&${inMonth}`),
    insights(`level=campaign&fields=campaign_id,campaign_name,objective,${NUMBERS}&limit=200&${inMonth}`),
    insights(`level=ad&fields=ad_id,ad_name,campaign_name,${NUMBERS}&limit=200&${inMonth}`),
    insights(`fields=spend,reach,clicks&breakdowns=age,gender&limit=100&${inMonth}`),
    insights(`fields=spend,reach,clicks&breakdowns=publisher_platform&limit=100&${inMonth}`),
    insights(`fields=spend,reach,clicks&breakdowns=region&limit=300&${inMonth}`),
    rows(get, `${id}/campaigns?fields=id,name,objective,effective_status,daily_budget,lifetime_budget,start_time,stop_time&limit=200`),
    rows(get, `${id}/adsets?fields=campaign_id,effective_status,daily_budget,lifetime_budget,end_time&limit=200` +
      `&effective_status=${encodeURIComponent('["ACTIVE"]')}`),
    insights(`level=campaign&fields=campaign_id,spend&limit=200&${range(now - 2 * DAY, now)}`),
    insights(`level=campaign&fields=campaign_id,spend,clicks,reach&limit=200&${range(now, now)}`),
  ]);
  // Meta gives budgets and account money in paise.
  const money = (v) => round(num(v) / 100);
  const spentLately = new Set(recent.filter((r) => num(r.spend) > 0).map((r) => r.campaign_id));
  const monthOfCampaign = Object.fromEntries(byCampaign.map((r) => [r.campaign_id, r]));
  const todayOf = Object.fromEntries(today.map((r) => [r.campaign_id, r]));
  const infoOf = Object.fromEntries(campaigns.map((c) => [c.id, c]));
  const ids = new Set([
    ...byCampaign.filter((r) => num(r.spend) > 0).map((r) => r.campaign_id),
    ...(month.current ? campaigns.filter((c) => c.effective_status === 'ACTIVE').map((c) => c.id) : []),
  ]);
  const list = [...ids].map((cid) => {
    const c = infoOf[cid] || {};
    const r = monthOfCampaign[cid] || {};
    const sets = adsets.filter((s) => s.campaign_id === cid);
    // The budget is on the campaign, or on its ad sets.
    const budget = (f) => money(c[f]) || round(sets.reduce((s, x) => s + num(x[f]), 0) / 100);
    const ends = c.stop_time || sets.map((s) => s.end_time).filter(Boolean).sort().pop() || '';
    const over = ends && Date.parse(ends) < now;
    let state = 'ended';
    if (month.current && c.effective_status === 'ACTIVE' && !over) state = spentLately.has(cid) ? 'running' : 'idle';
    else if (month.current && /PAUSED/.test(c.effective_status || '')) state = 'paused';
    return {
      id: cid, name: String(c.name || r.campaign_name || ''), objective: String(c.objective || r.objective || ''), state,
      perDay: budget('daily_budget'), lifetime: budget('lifetime_budget'), starts: c.start_time || '', ends,
      ...numbersOf(r), today: round(todayOf[cid]?.spend),
    };
  }).filter((c) => c.spend > 0 || c.state !== 'ended');
  const order = { running: 0, idle: 1, paused: 2, ended: 3 };
  list.sort((a, b) => order[a.state] - order[b.state] || b.spend - a.spend);

  const top = byAd.filter((r) => num(r.spend) > 0).sort((a, b) => num(b.spend) - num(a.spend)).slice(0, 40);
  let look = {};
  if (top.length) {
    try {
      const these = JSON.stringify([{ field: 'id', operator: 'IN', value: top.map((a) => a.ad_id) }]);
      const found = await rows(get, `${id}/ads?limit=50&filtering=${encodeURIComponent(these)}` +
        '&fields=effective_status,creative.thumbnail_width(320).thumbnail_height(320){thumbnail_url,instagram_permalink_url}');
      look = Object.fromEntries(found.map((a) => [a.id, a]));
    } catch (_) { /* the numbers show without pictures */ }
  }
  return {
    account: {
      name: account.name || '', status: num(account.account_status), currency: account.currency || 'INR',
      spentEver: money(account.amount_spent), limit: money(account.spend_cap), due: money(account.balance),
    },
    totals: numbersOf(total.data?.[0] || {}),
    today: {
      spend: round(today.reduce((s, r) => s + num(r.spend), 0)), clicks: today.reduce((s, r) => s + num(r.clicks), 0),
    },
    daily: daily.map((r) => ({ d: r.date_start, v: round(r.spend), clicks: num(r.clicks) })),
    campaigns: list,
    ads: top.map((a) => ({
      id: a.ad_id, name: String(a.ad_name || ''), campaign: String(a.campaign_name || ''),
      on: month.current && look[a.ad_id]?.effective_status === 'ACTIVE',
      thumb: look[a.ad_id]?.creative?.thumbnail_url || '', link: look[a.ad_id]?.creative?.instagram_permalink_url || '',
      ...numbersOf(a),
    })),
    ages: groupBy(people, 'age').sort((a, b) => a.k.localeCompare(b.k)),
    genders: groupBy(people, 'gender'),
    platforms: groupBy(platforms, 'publisher_platform'),
    regions: groupBy(regions, 'region').slice(0, 10),
  };
}

/** Reads one month and stores it. A part that fails keeps its last numbers
 * and says why. */
async function readMonth(db, get, month, now) {
  const at = new Date(now).toISOString();
  const doc = { year: month.y, month: month.m, checkedAt: at };
  const errors = {};
  const attempt = async (key, work) => {
    try {
      doc[key] = { ...(await work()), updatedAt: at };
    } catch (e) {
      errors[key] = say(e);
    }
  };
  let pages = null;
  try {
    pages = await rows(get, 'me/accounts?fields=name,link,followers_count,instagram_business_account{id,username}&limit=100');
  } catch (e) {
    errors.instagram = say(e);
  }
  await Promise.all([
    ...(pages ? Object.entries(API_BRANDS).map(([key, name]) => attempt(key, async () => {
      const page = pages.find((p) => p.instagram_business_account?.username === name);
      if (!page) throw new Error(`The token does not cover @${name}`);
      return readAccount(get, page, month, now);
    })) : []),
    attempt('ads', () => readAdAccount(get, month, now)),
  ]);
  doc.errors = errors;
  // Each part is replaced whole; a failed one is not named, so it stays.
  await db.collection('meta_analysis').doc(month.id).set(doc, { mergeFields: Object.keys(doc) });
  return { id: month.id, errors };
}

/** This month (and last month on days 1-2); with [older], also one earlier
 * month that has never been read, up to five back. */
async function readAnalysis(db, token, { now = Date.now(), fetcher, older = false } = {}) {
  const get = reader(token, fetcher);
  const months = monthsToRead(now);
  if (older) {
    let { y, m } = months[0];
    for (let i = 0; i < 5; i++) {
      [y, m] = m === 1 ? [y - 1, 12] : [y, m - 1];
      const month = { ...monthOf(y, m), current: false };
      if (months.some((x) => x.id === month.id)) continue;
      if ((await db.collection('meta_analysis').doc(month.id).get()).exists) continue;
      months.push(month);
      break;
    }
  }
  const done = [];
  for (const month of months) done.push(await readMonth(db, get, month, now));
  return done;
}

module.exports = { readAnalysis, actionsOf, groupBy };
