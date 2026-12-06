// Read-only: lists company notices that staff phones may try to delete or
// re-save (old birthday/anniversary notices, personal ones, fixed-id alerts).
// Usage: NODE_PATH=functions/node_modules node tools/inspect_notice_writes.mjs <service-account.json>
import { initializeApp, cert } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { readFileSync } from 'fs';
initializeApp({ credential: cert(JSON.parse(readFileSync(process.argv[2]))) });
const db = getFirestore();
const snap = await db.collection('company_notifications').get();
const now = new Date();
const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
const ts = (v) => (v && v.toDate ? v.toDate() : v ? new Date(v) : null);
let celebOld = [], personal = 0, total = snap.size, blank = 0;
for (const d of snap.docs) {
  const x = d.data();
  const type = String(x.type || '').toLowerCase();
  const isCeleb = type.includes('birthday') || type.includes('anniversary') || /celeb/i.test(d.id);
  const t = ts(x.timestamp);
  if (isCeleb && t && (today - new Date(t.getFullYear(), t.getMonth(), t.getDate())) / 864e5 > 1) celebOld.push(`${d.id} ${t.toISOString().slice(0, 10)}`);
  if (x.targetEmpId) personal++;
  if (!String(x.title || '').trim() && !String(x.content || '').trim()) blank++;
}
console.log({ total, personalTargetEmpId: personal, blank, oldCelebrations: celebOld.length });
console.log(celebOld.slice(0, 20).join('\n'));
