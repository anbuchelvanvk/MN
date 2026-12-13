// Today's metal rates for purchase bills, from IBJA (India Bullion and
// Jewellers Association: the official benchmark rates, ibjarates.com).
//
// IBJA publishes on working days (not Saturdays, Sundays or Central Govt.
// holidays), an AM and a PM rate, without GST: gold per 10 g (999, 995,
// 916, 750, 585), silver 999 per kg, platinum 999 per 10 g. These are
// stored per gram in metal_rates/latest (and a copy per day and session),
// which every phone reads. metalRatesDaily runs after each IBJA session;
// refreshMetalRates lets the Purchase Department, Accounts or the CEO fetch
// it again from the app.
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { getFirestore } = require('firebase-admin/firestore');

const URL = 'https://ibjarates.com/';

/** "11/12/2026" -> "2026-12-11". */
function isoDay(ddmmyyyy) {
  const m = /^(\d{2})\/(\d{2})\/(\d{4})$/.exec(ddmmyyyy);
  return m ? `${m[3]}-${m[2]}-${m[1]}` : '';
}

/**
 * The rate table rows on the IBJA page: [{ day, session, cols }] where cols
 * maps "Gold 999", "Silver 999", "Platinum 999"... to the published number.
 */
function parseRows(html) {
  const rows = [];
  for (const tr of String(html).match(/<tr[^>]*>[\s\S]*?<\/tr>/g) || []) {
    const s = /data-label="(AM|PM)"[^>]*>[\s\S]*?(\d{2}\/\d{2}\/\d{4})/.exec(tr);
    if (!s) continue;
    const cols = {};
    for (const c of tr.matchAll(/data-label="((?:Gold|Silver|Platinum) \d{3})"[^>]*>\s*([\d,.]+)/g)) {
      cols[c[1]] = Number(c[2].replace(/,/g, ''));
    }
    if (Object.keys(cols).length) rows.push({ day: isoDay(s[2]), session: s[1], cols });
  }
  return rows;
}

/** The latest published rates per gram (the PM rate when that day has one). */
function latestRates(html) {
  const rows = parseRows(html).filter((r) => r.day);
  if (!rows.length) return null;
  rows.sort((a, b) => (a.day === b.day ? (a.session === 'PM' ? 1 : -1) - (b.session === 'PM' ? 1 : -1) : a.day < b.day ? -1 : 1));
  const r = rows[rows.length - 1];
  const g = (k, per) => (r.cols[k] > 0 ? Math.round((r.cols[k] / per) * 100) / 100 : 0);
  const perGram = {
    'Gold 24K': g('Gold 999', 10),
    'Gold 22K': g('Gold 916', 10),
    'Gold 18K': g('Gold 750', 10),
    Silver: g('Silver 999', 1000),
    Platinum: g('Platinum 999', 10),
  };
  // A page that changed its layout must not store nonsense.
  const sane = perGram['Gold 24K'] > 1000 && perGram['Gold 24K'] < 100000
    && perGram['Gold 22K'] < perGram['Gold 24K'] && perGram.Silver > 10 && perGram.Silver < 10000;
  if (!sane) return null;
  return { day: r.day, session: r.session, perGram, published: r.cols };
}

async function fetchAndStore() {
  const res = await fetch(URL, { headers: { 'User-Agent': 'Mozilla/5.0 (compatible; MNFamilyRates/1.0)' } });
  if (!res.ok) throw new Error(`IBJA answered ${res.status}`);
  const rates = latestRates(await res.text());
  if (!rates) throw new Error('IBJA rates not found on the page');
  const db = getFirestore();
  const doc = {
    perGram: rates.perGram,
    published: rates.published,
    date: rates.day,
    session: rates.session,
    source: 'IBJA',
    fetchedAt: new Date().toISOString(),
  };
  await db.collection('metal_rates').doc('latest').set(doc);
  await db.collection('metal_rates').doc(`${rates.day}-${rates.session}`).set(doc);
  return doc;
}

exports.metalRatesDaily = onSchedule(
  // After IBJA's AM (around noon) and PM (around 5 PM) rates, Mon-Fri.
  { schedule: '30 12,17 * * 1-5', timeZone: 'Asia/Kolkata', region: 'asia-south1', timeoutSeconds: 60, retryCount: 2 },
  async () => {
    const doc = await fetchAndStore();
    console.log('Metal rates', doc.date, doc.session, doc.perGram);
  },
);

/** "Refresh" in the app: the Purchase Department, Accounts or the CEO. */
exports.refreshMetalRates = onCall({ region: 'asia-south1', timeoutSeconds: 60 }, async (req) => {
  const email = String(req.auth?.token?.email || '').toLowerCase();
  if (!email) throw new HttpsError('unauthenticated', 'Sign in first.');
  const user = (await getFirestore().collection('users').doc(email).get()).data() || {};
  const text = `${user.dept || ''} ${user.role || ''}`;
  const ok = String(user.roleType || '').toLowerCase() === 'ceo' || /purchase|account/i.test(text);
  if (!ok) throw new HttpsError('permission-denied', 'Only the Purchase Department, Accounts or the CEO refresh the rates.');
  try {
    const doc = await fetchAndStore();
    return { date: doc.date, session: doc.session, perGram: doc.perGram };
  } catch (e) {
    throw new HttpsError('unavailable', `Could not read today's IBJA rates: ${String(e.message || e).slice(0, 120)}`);
  }
});

exports._test = { parseRows, latestRates };
