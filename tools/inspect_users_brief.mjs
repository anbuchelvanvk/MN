// Read-only: each sign-in record's empId and role (no emails printed).
import { initializeApp, cert } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { readFileSync } from 'fs';
initializeApp({ credential: cert(JSON.parse(readFileSync(process.argv[2]))) });
const db = getFirestore();
for (const u of (await db.collection('users').get()).docs) {
  const x = u.data();
  console.log(String(x.empId).padEnd(10), String(x.roleType).padEnd(16), String(x.roleCode || x.role || '').padEnd(10), u.id.split('@')[0].slice(0, 4) + '…');
}
