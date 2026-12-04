// Move Bharathi Raja V's account (hr@mnj.com) from employee ID 7 to 50, so his
// attendance row (50) matches and ID 7 is free for Mohankumar.
//
// Dry run (shows what would change):   node tools/move_hr_to_50.mjs tools/service-account.json
// Apply:                                node tools/move_hr_to_50.mjs tools/service-account.json --apply
//
// Changes:
//   administration_employees/7  -> administration_employees/50 (id, empNo 50, initials BR); old doc deleted
//   users/hr@mnj.com            empId 7 -> 50
//   push_tokens/7               -> push_tokens/50
//   daily_reports/*/people/7    -> people/50 (empId 50)
//   mn_team_chats               senderId / receiverId 7 -> 50, readBy[] 7 -> 50
//   company_notifications       targetEmpIds / readByStaffIds / dismissedByStaffIds 7 -> 50
// Not changed: daily_reports attendance maps (keyed by the attendance sheet,
// where 7 is Mohankumar) and Konar PDF chunk number 7.
import { createRequire } from 'node:module';
import path from 'node:path';
const require = createRequire(import.meta.url);
const admin = require('firebase-admin');

const keyFile = path.resolve(process.argv[2] || 'tools/service-account.json');
const apply = process.argv.includes('--apply');
admin.initializeApp({ credential: admin.credential.cert(require(keyFile)) });
const db = admin.firestore();
const FROM = '7';
const TO = '50';
const EMAIL = 'hr@mnj.com';
const log = (...a) => console.log(apply ? '[write]' : '[dry-run]', ...a);
const swap = (arr) => (Array.isArray(arr) ? [...new Set(arr.map((x) => (String(x) === FROM ? TO : x)))] : arr);

const oldRef = db.doc(`administration_employees/${FROM}`);
const oldSnap = await oldRef.get();
if (!oldSnap.exists) {
  console.log('administration_employees/7 does not exist (already moved?). Nothing to do.');
  process.exit(0);
}
const old = oldSnap.data();
if (String(old.email || '').toLowerCase() !== EMAIL) {
  console.error(`Record 7 belongs to ${old.email}, not ${EMAIL}. Stopping.`);
  process.exit(1);
}
if ((await db.doc(`administration_employees/${TO}`).get()).exists) {
  console.error('administration_employees/50 already exists. Stopping so nothing is overwritten.');
  process.exit(1);
}

const writes = [];
writes.push(['set', `administration_employees/${TO}`, { ...old, id: TO, empId: TO, empNo: TO, initials: 'BR' }]);
writes.push(['delete', `administration_employees/${FROM}`]);
writes.push(['update', `users/${EMAIL}`, { empId: TO }]);

const tok = await db.doc(`push_tokens/${FROM}`).get();
if (tok.exists) {
  writes.push(['set', `push_tokens/${TO}`, { ...tok.data(), empId: TO }]);
  writes.push(['delete', `push_tokens/${FROM}`]);
}

for (const day of (await db.collection('daily_reports').get()).docs) {
  const p = await day.ref.collection('people').doc(FROM).get();
  if (p.exists) {
    writes.push(['set', `daily_reports/${day.id}/people/${TO}`, { ...p.data(), empId: TO }]);
    writes.push(['delete', `daily_reports/${day.id}/people/${FROM}`]);
  }
}

for (const d of (await db.collection('mn_team_chats').get()).docs) {
  const x = d.data();
  const patch = {};
  if (String(x.senderId) === FROM) patch.senderId = TO;
  if (String(x.receiverId) === FROM) patch.receiverId = TO;
  if (Array.isArray(x.readBy) && x.readBy.map(String).includes(FROM)) patch.readBy = swap(x.readBy);
  if (Object.keys(patch).length) writes.push(['update', `mn_team_chats/${d.id}`, patch]);
}

for (const d of (await db.collection('company_notifications').get()).docs) {
  const x = d.data();
  const patch = {};
  for (const k of ['targetEmpIds', 'readByStaffIds', 'dismissedByStaffIds', 'likedStaffIds']) {
    if (Array.isArray(x[k]) && x[k].map(String).includes(FROM)) patch[k] = swap(x[k]);
  }
  if (String(x.targetEmpId || '') === FROM) patch.targetEmpId = TO;
  if (Object.keys(patch).length) writes.push(['update', `company_notifications/${d.id}`, patch]);
}

for (const [op, p, data] of writes) log(op.padEnd(6), p, data && op !== 'set' ? JSON.stringify(data) : '');
if (!apply) {
  console.log(`\n${writes.length} changes. Run again with --apply to make them.`);
  process.exit(0);
}
const batch = db.batch();
for (const [op, p, data] of writes) {
  const ref = db.doc(p);
  if (op === 'set') batch.set(ref, data);
  else if (op === 'update') batch.update(ref, data);
  else batch.delete(ref);
}
await batch.commit();
console.log(`\nDone: ${writes.length} changes written.`);
process.exit(0);
