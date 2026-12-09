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
    out.push({ empId: String(s.handledById || ''), name: String(s.handledByName || ''), value: num(s.saleValue), at: s.billDate });
  }
  for (const l of leads) {
    const at = convertedAt(l);
    if (!at || billed.has(l.id)) continue;
    out.push({ empId: String(l.ownerId || ''), name: String(l.ownerName || ''), value: num(l.value), at });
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
const round3 = (v) => Math.round(v * 1000) / 1000;

/** Monthly scorecard fields for month [m] of [y]. [slotOf] maps empId -> slot. */
function monthFields(recs, y, m, slotOf) {
  const sales = recs.sales.filter((r) => inMonth(r.at, y, m));
  const schemes = recs.schemes.filter((r) => inMonth(r.at, y, m));
  const out = {};
  const always = isAppMonth(y, m);
  if (sales.length || always) {
    out.totalSalesActual = round2(sales.reduce((s, r) => s + r.value, 0));
    out.salesOrdersActual = sales.length;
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
    const p = (people[r.empId || r.name] ||= { empId: r.empId, name: r.name, sales: 0, value: 0 });
    p.sales += 1;
    p.value = round2(p.value + r.value);
  }
  return {
    count: sales.length,
    value: round2(sales.reduce((s, r) => s + r.value, 0)),
    depositGrams: round3(schemes.filter((r) => r.deposit).reduce((s, r) => s + r.grams, 0)),
    schemeAmount: round2(schemes.filter((r) => !r.deposit).reduce((s, r) => s + r.amount, 0)),
    schemes: schemes.length,
    people: Object.values(people).sort((a, b) => b.value - a.value),
  };
}

/** The months ({y, m}) and days a record (before and after a change) touches. */
function touched(before, after, kind) {
  const ats = [];
  for (const r of [before, after]) {
    if (!r) continue;
    if (kind === 'sale') ats.push(r.billDate);
    else if (kind === 'scheme') ats.push(r.date);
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
  const [sales, schemes, leads, users, konar] = await Promise.all([
    db.collection('instant_sales').get(),
    db.collection('scheme_sales').get(),
    db.collection('leads').get(),
    db.collection('users').get(),
    db.collection('app_settings').doc('konar').get(),
  ]);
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
    // The Targets page's numbers (the app's defaults until changed).
    if (!keep.has('totalSalesTarget')) fields.totalSalesTarget = num(targets.sales_value ?? 5000000);
    if (!keep.has('salesOrdersTarget')) fields.salesOrdersTarget = num(targets.sales_orders ?? 100);
    await ref.set({ month: m, year: y, ...fields, salesRecordedAt: new Date().toISOString() }, { merge: true });
  }
  for (const key of days) {
    const [y, m, d] = key.split('-').map(Number);
    await db.collection('daily_scorecards').doc(key).set(
      { year: y, month: m, day: d, sales: { ...dayFields(recs, key), recordedAt: new Date().toISOString() } },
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
    const { months, days } = touched(before, after, kind);
    await recompute(getFirestore(), months, days);
  });
}

exports.scorecardOnSale = trigger('instant_sales', 'sale');
exports.scorecardOnScheme = trigger('scheme_sales', 'scheme');
exports.scorecardOnLead = trigger('leads', 'lead');
exports.recompute = recompute;
exports._test = { records, monthFields, dayFields, touched, convertedAt, localParts };
