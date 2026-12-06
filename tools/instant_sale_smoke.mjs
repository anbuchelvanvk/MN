// One clearly marked test sale through the live Instant Sale function:
// saves it, waits for the server to add it to the Team Score sheet, prints
// the result, then removes the test sale from the app's database (the sheet
// row, if added, must be deleted by hand: Bill No "TEST-APP").
// node tools/instant_sale_smoke.mjs <service-account.json>
import { readFileSync } from 'fs';
import { initializeApp, cert } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

initializeApp({ credential: cert(JSON.parse(readFileSync(process.argv[2], 'utf8'))) });
const db = getFirestore();
const id = `SALE-TEST-${Date.now()}`;
const d = new Date();
const dm = `${String(d.getDate()).padStart(2, '0')}/${String(d.getMonth() + 1).padStart(2, '0')}`;
const ref = db.collection('instant_sales').doc(id);
await ref.set({
  id, billNo: 'TEST-APP2', billDate: d.toISOString(), brand: 'MN Jewel Park', saleValue: 1, metal: 'Gold',
  product: 'TEST - delete this row', detail: 'Ready Stock', payment: 'Nil', platform: 'Other',
  handledById: '', handledByName: 'Test', saleType: 'Direct Sale', createdBy: 'test', createdByName: 'Test',
  createdAt: d.toISOString(), sheetStatus: 'pending', sheetError: '',
  sheetCells: ['TEST-APP2', dm, 'MN Jewel Park', 1, 'No', 'No', 'TEST - delete this row', 'Ready Stock', 'Nil',
    'Nil', 'Nil', 'Other', 'Test', 'Direct Sale', '0.00%', 1, 0.97, 0],
});
let s = {};
for (let i = 0; i < 45; i++) {
  await new Promise((r) => setTimeout(r, 2000));
  s = (await ref.get()).data() || {};
  if (s.sheetStatus === 'added' || s.sheetStatus === 'failed') break;
}
console.log('status:', s.sheetStatus, '| row:', s.sheetRow ?? '-', '| error:', s.sheetError || '-');
await ref.delete();
console.log('test sale removed from the app database');
