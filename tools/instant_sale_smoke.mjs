// End-to-end check of the live Instant Sale functions: saves one test sale
// and one test scheme for today, waits for the server to add each to this
// month's tab (making the tab if needed), prints where they went, then
// removes them from the app's database. They are marked smokeTest, so the
// server empties their sheet rows again (a blank row is left, which the next
// real entry fills).
// node tools/instant_sale_smoke.mjs <service-account.json>
import { readFileSync } from 'fs';
import { initializeApp, cert } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

initializeApp({ credential: cert(JSON.parse(readFileSync(process.argv[2], 'utf8'))) });
const db = getFirestore();
const d = new Date();
const p2 = (n) => String(n).padStart(2, '0');
const dm = `${p2(d.getDate())}/${p2(d.getMonth() + 1)}`;
const base = { createdBy: 'test', createdByName: 'Test', createdAt: d.toISOString(), sheetStatus: 'pending',
  sheetError: '', smokeTest: true, handledById: '', handledByName: 'Test' };

async function run(col, id, rec) {
  const ref = db.collection(col).doc(id);
  await ref.set({ id, ...base, ...rec });
  let s = {};
  for (let i = 0; i < 60; i++) {
    await new Promise((r) => setTimeout(r, 2000));
    s = (await ref.get()).data() || {};
    if (s.sheetStatus === 'added' || s.sheetStatus === 'failed') break;
  }
  console.log(`${col}: ${s.sheetStatus} | tab: ${s.sheetTab || '-'} | row: ${s.sheetRow ?? '-'} | error: ${s.sheetError || '-'}`);
  await ref.delete();
}

const t = Date.now();
await run('instant_sales', `SALE-TEST-${t}`, {
  billNo: `TEST-${t}`, billDate: d.toISOString(), brand: 'MN Jewel Park', saleValue: 1,
  sheetCells: [`TEST-${t}`, dm, 'MN Jewel Park', 1, 'No', 'No', 'TEST', 'Ready Stock', 'Nil', 'Nil', 'Nil', 'Other',
    'Test', 'Direct Sale', '0.00%', 1, 0.97, 0],
});
await run('scheme_sales', `SCHEME-TEST-${t}`, {
  billNo: `TEST-${t}`, date: d.toISOString(), scheme: 'Monthly Scheme (New)', amount: 1,
  sheetCells: [`TEST-${t}`, `${dm}/${d.getFullYear()}`, 'Monthly Scheme (New)', 1, 'App', 'Other', 'Test', 'TEST'],
});
console.log('test records removed from the app database');
