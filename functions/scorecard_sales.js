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
const { getFirestore } = require('firebase-admin/firestore');

const SLOTS = { gokul: 'OSH', kaaviya: 'OS1', nisha: 'OS2', asha: 'ECE' };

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
  'google.blog', 'whatsapp.stories', 'whatsapp.channels',
];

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
    default: return [];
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
};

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
 * The monthly channel numbers: each published day counts what was typed or
 * what the app counted that day, whichever is more; the month is never less
 * than the app counted in it. With no published day, never less than what
 * is stored. [days] = the month's stored daily scorecards, [stored] = the
 * monthly scorecard.
 */
function channelFields(workflows, days, stored, y, m) {
  const published = days.filter((d) => d.status === 'published');
  const monthApp = workflowCounts(workflows, (at) => inMonth(at, y, m));
  const dayApp = {};
  for (const d of published) {
    const key = `${y}-${String(m).padStart(2, '0')}-${String(d.day).padStart(2, '0')}`;
    dayApp[key] = workflowCounts(workflows, (at) => onDay(at, key));
    d._key = key;
  }
  const dayCount = (d, item) => {
    const app = dayApp[d._key][item] || 0;
    return APP_ONLY.has(item) && d._key >= APP_ONLY_FROM ? app + typed(d, item) : Math.max(typed(d, item), app);
  };
  const dailySum = (item) => published.reduce((s, d) => s + dayCount(d, item), 0);
  const out = {};
  const put = (field, daily, app) => {
    const base = published.length ? daily : num(stored[`${field}Actual`]);
    out[`${field}Actual`] = Math.max(base, app);
  };
  for (const [item, field] of Object.entries(ITEM_FIELDS)) put(field, dailySum(item), monthApp[item]);
  put('webMnListing', dailySum('listing.website'), monthApp['listing.website'] - monthApp['listing.websiteVadivam']);
  out.webVadivamListingActual = Math.max(num(stored.webVadivamListingActual), monthApp['listing.websiteVadivam']);
  return out;
}

/** The months ({y, m}) and days a record (before and after a change) touches. */
function touched(before, after, kind) {
  const ats = [];
  for (const r of [before, after]) {
    if (!r) continue;
    if (kind === 'sale') ats.push(r.billDate);
    else if (kind === 'scheme') ats.push(r.date);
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
  const [sales, schemes, leads, users, konar, wfs] = await Promise.all([
    db.collection('instant_sales').get(),
    db.collection('scheme_sales').get(),
    db.collection('leads').get(),
    db.collection('users').get(),
    db.collection('app_settings').doc('konar').get(),
    db.collection('workflows').get(),
  ]);
  const workflows = wfs.docs.map((d) => d.data());
  const recs = records(
    sales.docs.map((d) => d.data()),
    schemes.docs.map((d) => d.data()),
    leads.docs.map((d) => ({ id: d.id, ...d.data() })),
  );
  const slotOf = {};
  for (const u of users.docs) {
    const code = String(u.get('roleCode') || '').toUpperCase();
    const empId = String(u.get('empId') || '');
    for (const [slot, role] of Object.entries(SLOTS)) if (code === role && empId && !slotOf[empId]) slotOf[empId] = slot;
  }
  const targets = (konar.exists && konar.get('targets')) || {};
  for (const { y, m } of months) {
    const fields = monthFields(recs, y, m, slotOf);
    if (!Object.keys(fields).length) continue;
    const ref = db.collection('monthly_scorecards').doc(`${y}_${m}`);
    const snap = await ref.get();
    const keep = new Set((snap.exists && snap.get('targetOverrides')) || []);
    // Reels, stories, listings, blogs, WhatsApp sharing (app months only).
    if (isAppMonth(y, m)) {
      const days = await db.collection('daily_scorecards').where('year', '==', y).where('month', '==', m).get();
      Object.assign(fields, channelFields(workflows, days.docs.map((d) => d.data()), snap.exists ? snap.data() : {}, y, m));
    }
    // The Targets page's numbers (the app's defaults until changed).
    if (!keep.has('totalSalesTarget')) fields.totalSalesTarget = num(targets.sales_value ?? 5000000);
    if (!keep.has('salesOrdersTarget')) fields.salesOrdersTarget = num(targets.sales_orders ?? 100);
    // Numbers the team lead or the CEO typed for the month stay as typed.
    for (const k of keep) delete fields[k];
    await ref.set({ month: m, year: y, ...fields, salesRecordedAt: new Date().toISOString() }, { merge: true });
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
      before.handledById === after.handledById && before.leadId === after.leadId) return;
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
  scoreEntries, channelFields,
  channelFields, typed,
};
