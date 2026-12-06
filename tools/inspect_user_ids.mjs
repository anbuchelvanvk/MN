// Read-only: compares each sign-in record (users/<email>.empId, which the
// server's rules use as "my id") with the staff record of the same email.
// A mismatch means that person's own saves are refused.
// Usage: NODE_PATH=functions/node_modules node tools/inspect_user_ids.mjs <service-account.json>
import { initializeApp, cert } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { readFileSync } from 'fs';
initializeApp({ credential: cert(JSON.parse(readFileSync(process.argv[2]))) });
const db = getFirestore();
const staff = new Map();
for (const col of ['online_department_employees', 'offline_department_employees']) {
  for (const d of (await db.collection(col).get()).docs) {
    const x = d.data();
    const email = String(x.email || '').toLowerCase().trim();
    if (email) staff.set(email, { id: String(x.id || d.id), empNo: String(x.empNo || ''), name: x.name, col });
  }
}
const users = (await db.collection('users').get()).docs;
let bad = 0;
for (const u of users) {
  const x = u.data();
  const s = staff.get(u.id.toLowerCase());
  const uid = String(x.empId || '');
  if (!s) { console.log('NO STAFF RECORD', u.id, 'users.empId=', uid, 'role=', x.roleType); bad++; continue; }
  if (uid !== s.id) { console.log('MISMATCH', u.id, s.name, 'users.empId=', JSON.stringify(uid), 'staff.id=', s.id, 'empNo=', s.empNo, 'role=', x.roleType); bad++; }
}
for (const [email, s] of staff) if (!users.some((u) => u.id.toLowerCase() === email)) { console.log('NO USERS DOC', email, s.name, s.id); bad++; }
console.log(`users: ${users.length}, staff with email: ${staff.size}, problems: ${bad}`);
