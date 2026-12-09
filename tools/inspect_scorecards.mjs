// Read-only: instant sales / schemes, converted leads and the stored
// scorecards for this month.
// node tools/inspect_scorecards.mjs <service-account.json>
import { readFileSync } from 'fs';
import { initializeApp, cert } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
initializeApp({ credential: cert(JSON.parse(readFileSync(process.argv[2], 'utf8'))) });
const db = getFirestore();
const now = new Date();
for (const col of ['instant_sales', 'scheme_sales']) {
  const s = await db.collection(col).get();
  console.log(`${col}: ${s.size}`);
  s.docs.slice(0, 10).forEach((d) => {
    const x = d.data();
    console.log('  ', x.billNo, x.billDate || x.date, x.saleValue ?? x.amount ?? x.grams, x.handledByName, x.sheetStatus, x.sheetTab || '', x.sheetError || '');
  });
}
const leads = await db.collection('leads').get();
const conv = leads.docs.map((d) => d.data()).filter((l) => (l.history || []).some((h) => h.text === 'Converted to order' && String(h.at).startsWith('2026-12')));
console.log('leads:', leads.size, '| converted in Dec:', conv.length, conv.map((l) => `${l.customerName}:${l.value}`).join(', '));
const m = await db.collection('monthly_scorecards').doc(`${now.getFullYear()}_${now.getMonth() + 1}`).get();
const md = m.data() || {};
console.log('monthly doc exists:', m.exists, '| totalSalesActual', md.totalSalesActual, '| salesOrdersActual', md.salesOrdersActual, '| gokulSales', md.gokulSales, '| updated', md.updatedAt || '');
const days = await db.collection('daily_scorecards').where('year', '==', now.getFullYear()).where('month', '==', now.getMonth() + 1).get();
console.log('daily docs this month:', days.size, days.docs.map((d) => `${d.id}:${d.data().status}`).join(' '));
if (days.size) console.log('daily keys:', Object.keys(days.docs[0].data()).join(','));
