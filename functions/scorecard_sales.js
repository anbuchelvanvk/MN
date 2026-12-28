// Records sales in the scorecards on the server, so every screen, the PDF
// and every phone see the same numbers whether or not someone has the
// scorecard open.
//
// Whenever a sale (instant_sales), a scheme joining (scheme_sales) or a lead
// changes, the month and day it belongs to are worked out again from all of
// them, with the app's rules:
//  * sales value / orders = every Instant Sale + every lead converted
//    without one (a sale typed for a lead counts once);
//  * each sales slot's sales (OSH Gokul, OS1 Kaaviya, OS2 Nisha, ECE Asha);
//  * schemes: one-time deposit grams, monthly scheme value, and each slot's
//    schemes (₹) and gold (g).
// They are merged into monthly_scorecards/{y}_{m} (only when the month has
// any; targets the team lead typed stay) and into
// daily_scorecards/{yyyy-mm-dd}.sales (that day's sales, shown on the daily
// scorecard).
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { getFirestore, FieldPath } = require('firebase-admin/firestore');

const SLOTS = { gokul: 'OSH', kaaviya: 'OS1', nisha: 'OS2', asha: 'ECE' };

// Monthly scorecard numbers the app counts. A number typed for one of them
// is kept in appExtras (what was typed beyond the app's count) and added to
// the app's count, so new sales and schemes keep adding up.
const APP_FIELDS = [
  'totalSalesActual', 'salesOrdersActual',
  'schemeConversionsActual', 'monthlySchemeActual',
  ...Object.keys(SLOTS).flatMap((s) => [`${s}Sales`, `${s}Schemes`, `${s}Gold`]),
];

const RUPEE_FIELDS = new Set(APP_FIELDS.filter((f) => /(Sales|Schemes)$/.test(f))
  .concat('totalSalesActual', 'monthlySchemeActual'));

/**
 * A person's sales role (OSH, OS1, OS2, ECE or ''), as the app works it out
 * (KonarTaskCatalog.resolveRoleCode): their roleCode, else a code in their
 * title ("Online Sale Person 2 (OS2)"), else their title, email or id.
 */
function salesRoleOf(u) {
  const code = String(u.roleCode || '').toUpperCase().trim();
  if (code) return Object.values(SLOTS).includes(code) ? code : '';
  const role = String(u.role || u.designation || '');
  const r = role.toLowerCase();
  const e = String(u.email || '').toLowerCase().trim();
  const i = String(u.empId || u.id || '').toUpperCase().trim();
  const stated = /\((OTM|OSH|OS1|OS2|ASS\.VPE|VPE|AC|OSS|DVP|CC|ECE)\)/i.exec(role);
  if (stated) return Object.values(SLOTS).includes(stated[1].toUpperCase()) ? stated[1].toUpperCase() : '';
  if (e.includes('gokul') || i === '6' || r.includes('sale head') || r.includes('sales head') || r === 'osh') return 'OSH';
  if (e.includes('kaaviya') || i === '65' || r.includes('sales person 1') || r.includes('sale person 1') || r === 'os1') return 'OS1';
  if (e.includes('nisha') || i === '67' || r.includes('sales person 2') || r.includes('sale person 2') || r === 'os2') return 'OS2';
  if (/ece@/.test(e) || r.includes('e-commerce') || r.includes('ecommerce') || r === 'ece') return 'ECE';
  return '';
}

/**
 * The app's counts in [fields] plus what was typed on top (appExtras). A
 * number typed before extras existed (listed in targetOverrides) becomes an
 * extra: what was typed beyond today's count. Returns the extras to store
 * and the overrides that stay.
 */
function addExtras(fields, stored, keep) {
  const extras = { ...((stored && stored.appExtras) || {}) };
  const left = new Set(keep);
  for (const f of [...APP_FIELDS, ...CHANNEL_ACTUALS]) {
    if (!(f in fields)) continue;
    const channel = CHANNEL_ACTUALS.includes(f);
    if (left.delete(f)) {
      const extra = num(stored[f]) - fields[f];
      if (channel) {
        // A whole number typed for the month: what it has beyond the count.
        // Once the count is past it, the count is the number.
        if (extra > 0) extras[f] = extra;
        else delete extras[f];
      } else if (!(f in extras) && Math.abs(extra) > 1e-9) extras[f] = extra;
    }
    // Less than a rupee was never typed: the edit form used to round.
    if (RUPEE_FIELDS.has(f) && Math.abs(num(extras[f])) < 1) delete extras[f];
    const v = fields[f] + num(extras[f]);
    const whole = channel || f === 'salesOrdersActual';
    const grams = f.endsWith('Gold') || f === 'schemeConversionsActual';
    fields[f] = Math.max(0, whole ? Math.round(v) : grams ? round3(v) : round2(v));
  }
  return { extras, keep: left };
}

// From this month (the first with Instant Sale) the app's numbers are the
// scorecard's, zeros included (e.g. after an order is deleted); earlier
// months keep what was typed from the sheet unless the app has something.
const APP_START = { y: 2026, m: 12 };
const isAppMonth = (y, m) => y > APP_START.y || (y === APP_START.y && m >= APP_START.m);

// The app's times are the phone's local time (India) without a zone.
const IST_MS = 5.5 * 3600 * 1000;
function localParts(iso) {
  if (!iso) return null;
  const s = String(iso);
  // "2026-12-09T10:00:00.000" (no zone): already local.
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(s);
  if (!m) return null;
  if (/[zZ]|[+-]\d{2}:?\d{2}$/.test(s)) {
    const d = new Date(new Date(s).getTime() + IST_MS);
    return { y: d.getUTCFullYear(), m: d.getUTCMonth() + 1, d: d.getUTCDate() };
  }
  return { y: Number(m[1]), m: Number(m[2]), d: Number(m[3]) };
}
const dayKey = (p) => `${p.y}-${String(p.m).padStart(2, '0')}-${String(p.d).padStart(2, '0')}`;

/** When a lead was converted (null if not, or its order was deleted). */
function convertedAt(lead) {
  const h = Array.isArray(lead.history) ? lead.history : [];
  for (let i = h.length - 1; i >= 0; i--) {
    const t = String(h[i]?.text || '');
    if (t.startsWith('Order #') && t.endsWith(' deleted')) return null;
    if (t === 'Converted to order') return h[i].at || null;
  }
  return null;
}

const num = (v) => (typeof v === 'number' ? v : Number(v) || 0);

/**
 * The sales records of a period: [{empId, name, value, at}] from Instant
 * Sales and leads converted without one; plus the scheme joinings
 * [{empId, deposit, grams, amount, at}].
 */
function records(sales, schemes, leads) {
  const billed = new Set(sales.map((s) => s.leadId).filter(Boolean));
  const out = [];
  for (const s of sales) {
    // bill: the products of one bill are one order.
    const no = String(s.billNo || '').trim().toLowerCase();
    const bill = s.billKey || (no ? `${String(s.brand || '').trim()}|${no}` : `sale|${s.id || out.length}`);
    out.push({
      empId: String(s.handledById || ''), name: String(s.handledByName || ''), value: num(s.saleValue), at: s.billDate, bill,
    });
  }
  for (const l of leads) {
    const at = convertedAt(l);
    if (!at || billed.has(l.id)) continue;
    out.push({ empId: String(l.ownerId || ''), name: String(l.ownerName || ''), value: num(l.value), at, bill: `lead|${l.id}` });
  }
  const sch = schemes.map((s) => ({
    empId: String(s.handledById || ''),
    name: String(s.handledByName || ''),
    deposit: s.scheme === 'One Time Deposit',
    grams: num(s.grams),
    amount: num(s.amount),
    at: s.date,
  }));
  return { sales: out, schemes: sch };
}

const inMonth = (at, y, m) => {
  const p = localParts(at);
  return p && p.y === y && p.m === m;
};
const onDay = (at, key) => {
  const p = localParts(at);
  return p && dayKey(p) === key;
};

const round2 = (v) => Math.round(v * 100) / 100;
/** How many orders (bills) [rows] are. */
const bills = (rows) => new Set(rows.map((r) => r.bill)).size;
const round3 = (v) => Math.round(v * 1000) / 1000;

/** Monthly scorecard fields for month [m] of [y]. [slotOf] maps empId -> slot. */
function monthFields(recs, y, m, slotOf) {
  const sales = recs.sales.filter((r) => inMonth(r.at, y, m));
  const schemes = recs.schemes.filter((r) => inMonth(r.at, y, m));
  const out = {};
  const always = isAppMonth(y, m);
  if (sales.length || always) {
    out.totalSalesActual = round2(sales.reduce((s, r) => s + r.value, 0));
    out.salesOrdersActual = bills(sales);
    for (const slot of Object.keys(SLOTS)) out[`${slot}Sales`] = 0;
    for (const r of sales) {
      const slot = slotOf[r.empId];
      if (slot) out[`${slot}Sales`] = round2(out[`${slot}Sales`] + r.value);
    }
  }
  if (schemes.length || always) {
    out.schemeConversionsActual = round3(schemes.filter((r) => r.deposit).reduce((s, r) => s + r.grams, 0));
    out.monthlySchemeActual = round2(schemes.filter((r) => !r.deposit).reduce((s, r) => s + r.amount, 0));
    for (const slot of Object.keys(SLOTS)) {
      out[`${slot}Schemes`] = 0;
      out[`${slot}Gold`] = 0;
    }
    for (const r of schemes) {
      const slot = slotOf[r.empId];
      if (!slot) continue;
      if (r.deposit) out[`${slot}Gold`] = round3(out[`${slot}Gold`] + r.grams);
      else out[`${slot}Schemes`] = round2(out[`${slot}Schemes`] + r.amount);
    }
  }
  return out;
}

/** The daily scorecard's `sales` for day [key] ("2026-12-09"). */
function dayFields(recs, key) {
  const sales = recs.sales.filter((r) => onDay(r.at, key));
  const schemes = recs.schemes.filter((r) => onDay(r.at, key));
  const people = {};
  for (const r of sales) {
    const p = (people[r.empId || r.name] ||= { empId: r.empId, name: r.name, sales: 0, value: 0, _b: new Set() });
    p._b.add(r.bill);
    p.sales = p._b.size;
    p.value = round2(p.value + r.value);
  }
  for (const p of Object.values(people)) delete p._b;
  return {
    count: bills(sales),
    value: round2(sales.reduce((s, r) => s + r.value, 0)),
    depositGrams: round3(schemes.filter((r) => r.deposit).reduce((s, r) => s + r.grams, 0)),
    schemeAmount: round2(schemes.filter((r) => !r.deposit).reduce((s, r) => s + r.amount, 0)),
    schemes: schemes.length,
    people: Object.values(people).sort((a, b) => b.value - a.value),
  };
}

// ------------------------------------------------- connected to-dos ---
// A finished connected to-do counts on the scorecards: each one adds 1 to
// the items below on the day its last step was finished (same list as
// KonarStore.scoreKeysOf in the app).
const AUTO_KEYS = [
  'instagram.contentReel', 'instagram.productReel', 'instagram.stories', 'instagram.carousel',
  'listing.website', 'listing.app', 'listing.meta', 'listing.google', 'listing.pinterest', 'listing.websiteVadivam',
  'google.blog', 'whatsapp.stories', 'whatsapp.channels', 'whatsapp.campaign',
  'instagram.campaign', 'mobileApp.campaign', 'mobileApp.notification', 'google.campaign',
  'otherSocial.snapchat', 'otherSocial.shorts', 'otherSocial.linkedin', 'otherSocial.xpost',
  'website.campaign',
];

// Connected to-do type -> the item one finished adds to
// (KonarStore.channelTodoKeys in the app).
const CHANNEL_TODOS = {
  blog: 'google.blog',
  insta_campaign: 'instagram.campaign',
  wa_stories: 'whatsapp.stories',
  wa_channels: 'whatsapp.channels',
  wa_campaign: 'whatsapp.campaign',
  app_campaign: 'mobileApp.campaign',
  google_campaign: 'google.campaign',
  snapchat: 'otherSocial.snapchat',
  shorts: 'otherSocial.shorts',
};

// The online team's daily duties that count (KonarStore.scoreDuties): their
// to-dos are personal_todos "DUTY-<duty id>-<day>-<time>". Each adds its
// count (doneCount; 1 when simply marked done) to its item that day.
const SCORE_DUTIES = {
  'konar-product-reel': 'instagram.productReel',
  'konar-insta-story': 'instagram.stories',
  'konar-carousel': 'instagram.carousel',
  'konar-insta-campaign': 'instagram.campaign',
  'konar-web-campaign': 'website.campaign',
  'konar-wa-story': 'whatsapp.stories',
  'konar-wa-channel': 'whatsapp.channels',
  'konar-wa-campaign': 'whatsapp.campaign',
  'konar-app-campaign': 'mobileApp.campaign',
  'konar-push': 'mobileApp.notification',
  'konar-blog': 'google.blog',
  'konar-google-campaign': 'google.campaign',
  'konar-snapchat': 'otherSocial.snapchat',
  'konar-shorts': 'otherSocial.shorts',
  'konar-linkedin': 'otherSocial.linkedin',
  'konar-x': 'otherSocial.xpost',
};

/** A scorecard duty to-do with a count as a counted entry (or null). */
function dutyEntry(id, t) {
  if (!t) return null;
  const count = num(t.doneCount) > 0 ? Math.round(num(t.doneCount)) : (t.status === 'completed' ? 1 : 0);
  if (count <= 0) return null;
  // The longest id first ("konar-x" must not take "konar-x..." of another).
  const duties = Object.entries(SCORE_DUTIES).sort((a, b) => b[0].length - a[0].length);
  for (const [duty, key] of duties) {
    if (!String(id).startsWith(`DUTY-${duty}-`)) continue;
    const day = /^\d{4}-\d{2}-\d{2}/.exec(String(t.forDate || ''));
    return day ? { kind: 'duty', key, n: count, at: `${day[0]}T12:00:00` } : null;
  }
  return null;
}

// Connected to-do types that became the duties above (WorkflowTemplate.
// nowDailyDuties in the app): one finished from this day no longer counts.
const TAKEN_OVER = new Set([
  'product_reel', 'stories', 'carousel', 'insta_campaign', 'wa_stories', 'wa_channels',
  'wa_campaign', 'app_campaign', 'google_campaign', 'blog', 'snapchat', 'shorts',
]);
const TAKEN_OVER_FROM = '2026-12-19';

// Items that became connected to-dos (and the OTM's duties) later: from
// that day the app's count plus what was typed
// (DailyScorecardModel.appCountedLater in the app).
const APP_ONLY_LATER_FROM = '2026-12-18';
const APP_ONLY_LATER = new Set([
  'instagram.campaign', 'whatsapp.stories', 'whatsapp.channels', 'whatsapp.campaign',
  'mobileApp.campaign', 'mobileApp.notification', 'google.blog', 'google.campaign',
  'otherSocial.snapchat', 'otherSocial.shorts', 'otherSocial.linkedin', 'otherSocial.xpost',
  'website.campaign',
]);

// Blogs: 2 a week, 8 for the month (DailyScorecardModel.monthlyBlogTarget).
const MONTHLY_BLOG_TARGET = 8;

// From this day reels, stories, carousels and listings are the app's count
// plus whatever was typed for work outside the app
// (DailyScorecardModel.appCountedFrom / appCountedKeys in the app).
const APP_ONLY_FROM = '2026-12-15';
const APP_ONLY = new Set([
  'instagram.contentReel', 'instagram.productReel', 'instagram.stories', 'instagram.carousel',
  'listing.website', 'listing.app', 'listing.meta', 'listing.google', 'listing.pinterest',
]);

// WhatsApp, blogs and Google are typed on the daily scorecard.
function scoreKeysOf(w) {
  switch (w.templateKey) {
    case 'content_reel': return ['instagram.contentReel'];
    case 'product_reel': return ['instagram.productReel'];
    case 'stories': return ['instagram.stories'];
    case 'carousel': return ['instagram.carousel'];
    case 'website_listing': {
      const platforms = Array.isArray(w.platforms) && w.platforms.length ? w.platforms.map(String) : ['Website'];
      return [
        ...platforms.map((p) => `listing.${p.toLowerCase()}`),
        ...(w.brand === 'Vadivam' && platforms.includes('Website') ? ['listing.websiteVadivam'] : []),
      ];
    }
    default: return CHANNEL_TODOS[w.templateKey] ? [CHANNEL_TODOS[w.templateKey]] : [];
  }
}

/** The steps of a stored connected to-do, in order. */
function stepsOf(w) {
  const raw = w.steps;
  if (Array.isArray(raw)) return raw.filter((x) => x && typeof x === 'object');
  if (!raw || typeof raw !== 'object') return [];
  const n = Number(w.stepCount) || Object.keys(raw).length;
  const out = [];
  for (let i = 0; i < n; i++) if (raw[String(i)] && typeof raw[String(i)] === 'object') out.push(raw[String(i)]);
  return out;
}

/** When a connected to-do was finished (every step done, photos there,
 * checkers ticked), or null (same rules as the app's Workflow). */
function workflowFinishedAt(w) {
  if (!w || w.kind === 'order') return null;
  const steps = stepsOf(w);
  if (!steps.length) return null;
  for (const s of steps) {
    const assignees = Array.isArray(s.assignees) ? s.assignees.map(String) : [];
    const doneBy = s.doneBy && typeof s.doneBy === 'object' ? s.doneBy : {};
    const checkedBy = s.checkedBy && typeof s.checkedBy === 'object' ? s.checkedBy : {};
    const checkers = Array.isArray(s.checkers) ? s.checkers.map(String) : [];
    const photos = s.photos && typeof s.photos === 'object' ? s.photos : {};
    const needsPhoto = typeof s.needsPhoto === 'boolean' ? s.needsPhoto : (s.type || 'work') === 'work';
    const everyone = assignees.length > 0 && assignees.every((a) => a in doneBy);
    const photoOk = !needsPhoto || assignees.some((a) => photos[a] === true);
    const checked = checkers.every((c) => c in checkedBy);
    if (!(everyone && photoOk && checked)) return null;
  }
  const last = steps[steps.length - 1];
  let best = null;
  for (const v of [...Object.values(last.doneBy || {}), ...Object.values(last.checkedBy || {})]) {
    const t = new Date(String(v)).getTime();
    if (!Number.isNaN(t) && (best === null || t > best.t)) best = { t, v: String(v) };
  }
  return best ? best.v : (w.createdAt || null);
}

function listingPlatforms(w) {
  return Array.isArray(w.platforms) && w.platforms.length ? w.platforms.map(String) : ['Website'];
}

/** What a connected to-do adds to the scorecards: [{ key, n, at }]. A
 * listing counts the numbers entered at its Listing step, on that day; an
 * older one without numbers, and everything else, once when finished. */
function scoreEntries(w) {
  if (!w || w.kind === 'order') return [];
  if (w.kind === 'duty') return [{ key: w.key, n: w.n || 1, at: w.at }];
  const done = w.listingDone && typeof w.listingDone === 'object' ? w.listingDone : null;
  if (w.templateKey === 'website_listing' && done && Object.keys(done).length && w.listingAt) {
    const platforms = listingPlatforms(w);
    return [
      ...platforms.map((p) => ({ key: `listing.${p.toLowerCase()}`, n: num(done[p]), at: String(w.listingAt) })),
      ...(w.brand === 'Vadivam' && platforms.includes('Website')
        ? [{ key: 'listing.websiteVadivam', n: num(done.Website), at: String(w.listingAt) }]
        : []),
    ];
  }
  const at = workflowFinishedAt(w);
  if (at && TAKEN_OVER.has(w.templateKey)) {
    const p = localParts(at);
    if (p && dayKey(p) >= TAKEN_OVER_FROM) return [];
  }
  return at ? scoreKeysOf(w).map((key) => ({ key, n: 1, at })) : [];
}

/** Counts by item of what the connected to-dos added when [when](at) says. */
function workflowCounts(workflows, when) {
  const out = Object.fromEntries(AUTO_KEYS.map((k) => [k, 0]));
  for (const w of workflows) {
    for (const e of scoreEntries(w)) {
      if (e.n > 0 && when(e.at)) out[e.key] = (out[e.key] || 0) + e.n;
    }
  }
  return out;
}

// Daily item -> monthly field (without Actual). Website listings are split
// by brand below.
const ITEM_FIELDS = {
  'instagram.contentReel': 'instaContentReel',
  'instagram.productReel': 'instaProductReel',
  'instagram.stories': 'instaStories',
  'instagram.carousel': 'instaCarousel',
  'listing.meta': 'metaListing',
  'listing.pinterest': 'osmPinterest',
  'listing.app': 'appMnListing',
  'listing.google': 'googleListing',
  'google.blog': 'googleBlogs',
  'whatsapp.stories': 'waStories',
  'whatsapp.channels': 'waChannels',
  'whatsapp.campaign': 'waCampaign',
  'instagram.campaign': 'instaCampaign',
  'mobileApp.campaign': 'appCampaign',
  'mobileApp.notification': 'appNotification',
  'google.campaign': 'googleCampaign',
  'otherSocial.snapchat': 'osmSnapchat',
  'otherSocial.shorts': 'osmShorts',
  'otherSocial.linkedin': 'osmLinkedin',
  'otherSocial.xpost': 'osmXPost',
  'website.campaign': 'webCampaign',
};

// The channel numbers of the month. One typed for the month is kept in
// appExtras too (on top of the count), so it never stands still.
const CHANNEL_ACTUALS = [...Object.values(ITEM_FIELDS), 'webMnListing', 'webVadivamListing'].map((f) => `${f}Actual`);

/** The number typed on a stored daily scorecard for "channel.item" (Pinterest
 * may still be under Other Social Media on older days). */
function typed(day, key) {
  const [ch, item] = key.split('.');
  for (const c of day.channels || []) {
    for (const i of c.items || []) {
      if (i.key !== item) continue;
      if (c.key === ch || (item === 'pinterest' && c.key === 'otherSocial')) return num(i.done);
    }
  }
  return 0;
}

/**
 * The monthly channel numbers: everything the app counted in the month (on
 * days not published yet too), plus what the published days add: from the
 * app-counted dates all that was typed, before them what was typed beyond the
 * app's count. A draft's typed numbers do not count. [days] = the month's
 * stored daily scorecards, [stored] = the monthly scorecard.
 */
function channelFields(workflows, days, stored, y, m) {
  const monthApp = workflowCounts(workflows, (at) => inMonth(at, y, m));
  const published = days.filter((d) => d.status === 'published').map((day) => {
    const key = `${y}-${String(m).padStart(2, '0')}-${String(day.day).padStart(2, '0')}`;
    return { day, key, app: workflowCounts(workflows, (at) => onDay(at, key)) };
  });
  const added = (d, item) => {
    const appOnly = (APP_ONLY.has(item) && d.key >= APP_ONLY_FROM) ||
      (APP_ONLY_LATER.has(item) && d.key >= APP_ONLY_LATER_FROM);
    const n = typed(d.day, item);
    return appOnly ? n : Math.max(0, n - (d.app[item] || 0));
  };
  const total = (item) => published.reduce((s, d) => s + added(d, item), monthApp[item] || 0);
  const out = {};
  for (const [item, field] of Object.entries(ITEM_FIELDS)) out[`${field}Actual`] = total(item);
  // Every website listing (both brands), as on the daily scorecard.
  out.webMnListingActual = total('listing.website');
  out.webVadivamListingActual = monthApp['listing.websiteVadivam'] || 0;
  if (!(stored.targetOverrides || []).includes('googleBlogsTarget')) out.googleBlogsTarget = MONTHLY_BLOG_TARGET;
  return out;
}

/** The months ({y, m}) and days a record (before and after a change) touches. */
function touched(before, after, kind) {
  const ats = [];
  for (const r of [before, after]) {
    if (!r) continue;
    if (kind === 'sale') ats.push(r.billDate);
    else if (kind === 'scheme') ats.push(r.date);
    else if (kind === 'duty') ats.push(r.at);
    else if (kind === 'workflow') {
      ats.push(workflowFinishedAt(r));
      if (r.listingAt) ats.push(String(r.listingAt));
    }
    else ats.push(convertedAt(r));
  }
  const months = new Map();
  const days = new Set();
  for (const at of ats) {
    const p = localParts(at);
    if (!p) continue;
    months.set(`${p.y}_${p.m}`, { y: p.y, m: p.m });
    days.add(dayKey(p));
  }
  return { months: [...months.values()], days: [...days] };
}

async function recompute(db, months, days) {
  if (!months.length && !days.length) return;
  const [sales, schemes, leads, users, konar, wfs, duties] = await Promise.all([
    db.collection('instant_sales').get(),
    db.collection('scheme_sales').get(),
    db.collection('leads').get(),
    db.collection('users').get(),
    db.collection('app_settings').doc('konar').get(),
    db.collection('workflows').get(),
    // The OTM's scorecard duties' to-dos ("DUTY-konar-...").
    db.collection('personal_todos')
      .orderBy(FieldPath.documentId()).startAt('DUTY-konar-').endAt('DUTY-konar-\uf8ff').get(),
  ]);
  const workflows = [
    ...wfs.docs.map((d) => d.data()),
    ...duties.docs.map((d) => dutyEntry(d.id, d.data())).filter(Boolean),
  ];
  const recs = records(
    sales.docs.map((d) => d.data()),
    schemes.docs.map((d) => d.data()),
    leads.docs.map((d) => ({ id: d.id, ...d.data() })),
  );
  const slotOf = {};
  for (const u of users.docs) {
    const code = salesRoleOf({ ...u.data(), id: u.id });
    const empId = String(u.get('empId') || '');
    for (const [slot, role] of Object.entries(SLOTS)) if (code === role && empId && !slotOf[empId]) slotOf[empId] = slot;
  }
  const targets = (konar.exists && konar.get('targets')) || {};
  for (const { y, m } of months) {
    const fields = monthFields(recs, y, m, slotOf);
    if (!Object.keys(fields).length) continue;
    const ref = db.collection('monthly_scorecards').doc(`${y}_${m}`);
    const snap = await ref.get();
    const stored = snap.exists ? snap.data() : {};
    // Reels, stories, listings, blogs, WhatsApp sharing (app months only).
    if (isAppMonth(y, m)) {
      const days = await db.collection('daily_scorecards').where('year', '==', y).where('month', '==', m).get();
      Object.assign(fields, channelFields(workflows, days.docs.map((d) => d.data()), stored, y, m));
    }
    const typed = addExtras(fields, stored, stored.targetOverrides || []);
    const keep = typed.keep;
    // The Targets page's numbers (the app's defaults until changed).
    if (!keep.has('totalSalesTarget')) fields.totalSalesTarget = num(targets.sales_value ?? 5000000);
    if (!keep.has('salesOrdersTarget')) fields.salesOrdersTarget = num(targets.sales_orders ?? 100);
    // Numbers the team lead or the CEO typed for the month stay as typed.
    for (const k of keep) delete fields[k];
    await ref.set(
      {
        month: m, year: y, ...fields,
        targetOverrides: [...keep].sort(),
        salesRecordedAt: new Date().toISOString(),
      },
      { merge: true },
    );
    // Replaced whole (not merged), so an extra taken off stays off.
    await ref.update({ appExtras: typed.extras });
  }
  for (const key of days) {
    const [y, m, d] = key.split('-').map(Number);
    await db.collection('daily_scorecards').doc(key).set(
      {
        year: y, month: m, day: d,
        sales: { ...dayFields(recs, key), recordedAt: new Date().toISOString() },
        // What the app counted that day (finished connected to-dos), by item.
        auto: workflowCounts(workflows, (at) => onDay(at, key)),
      },
      { merge: true },
    );
  }
}

function trigger(collection, kind) {
  return onDocumentWritten({ document: `${collection}/{id}`, region: 'asia-south1', maxInstances: 1 }, async (event) => {
    const before = event.data?.before?.exists ? event.data.before.data() : null;
    const after = event.data?.after?.exists ? event.data.after.data() : null;
    // Only changes that move a number (not the sheet status, photo links ...).
    if (kind === 'sale' && before && after &&
      before.saleValue === after.saleValue && before.billDate === after.billDate &&
      before.handledById === after.handledById && before.leadId === after.leadId &&
      // Orders are counted by bill.
      before.billNo === after.billNo && before.brand === after.brand) return;
    if (kind === 'scheme' && before && after &&
      before.grams === after.grams && before.amount === after.amount && before.date === after.date &&
      before.handledById === after.handledById && before.scheme === after.scheme) return;
    if (kind === 'lead' && convertedAt(before || {}) === convertedAt(after || {}) &&
      num(before?.value) === num(after?.value) && before?.ownerId === after?.ownerId) return;
    // A connected to-do counts only when it is finished (or stops being).
    if (kind === 'workflow' && JSON.stringify(scoreEntries(before)) === JSON.stringify(scoreEntries(after))) return;
    const { months, days } = touched(before, after, kind);
    await recompute(getFirestore(), months, days);
  });
}

exports.scorecardOnSale = trigger('instant_sales', 'sale');
exports.scorecardOnScheme = trigger('scheme_sales', 'scheme');
exports.scorecardOnLead = trigger('leads', 'lead');
exports.scorecardOnWorkflow = trigger('workflows', 'workflow');
// The OTM's push notification / LinkedIn / X duty to-dos, done or undone.
exports.scorecardOnDuty = onDocumentWritten(
  { document: 'personal_todos/{id}', region: 'asia-south1', maxInstances: 1 },
  async (event) => {
    const id = String(event.params.id || '');
    if (!id.startsWith('DUTY-konar-')) return;
    const before = event.data?.before?.exists ? dutyEntry(id, event.data.before.data()) : null;
    const after = event.data?.after?.exists ? dutyEntry(id, event.data.after.data()) : null;
    if (JSON.stringify(before) === JSON.stringify(after)) return;
    const { months, days } = touched(before, after, 'duty');
    await recompute(getFirestore(), months, days);
  },
);
// A day's scorecard saved by the team lead: the month adds its numbers up.
exports.scorecardOnDay = onDocumentWritten(
  { document: 'daily_scorecards/{day}', region: 'asia-south1', maxInstances: 1 },
  async (event) => {
    const before = event.data?.before?.exists ? event.data.before.data() : null;
    const after = event.data?.after?.exists ? event.data.after.data() : null;
    // Only the team lead's changes (the server's own writes touch sales / auto).
    const strip = (x) => {
      if (!x) return null;
      const { sales, auto, ...rest } = x;
      return JSON.stringify({ status: rest.status, channels: rest.channels });
    };
    if (strip(before) === strip(after)) return;
    const x = after || before;
    if (!x || !x.year || !x.month || !isAppMonth(Number(x.year), Number(x.month))) return;
    await recompute(getFirestore(), [{ y: Number(x.year), m: Number(x.month) }], []);
  },
);
exports.recompute = recompute;
exports._test = {
  records, monthFields, dayFields, touched, convertedAt, localParts, scoreKeysOf, workflowFinishedAt, workflowCounts,
  scoreEntries, channelFields, typed, salesRoleOf, addExtras, APP_FIELDS, dutyEntry, CHANNEL_TODOS, SCORE_DUTIES,
};
