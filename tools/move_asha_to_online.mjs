// Bernet asha (aashaece@mnj.com, E-Commerce Executive) is an Online team
// member, not outside support. Moves her from EXT-ECE in
// external_support_employees to 73 (her attendance sheet number) in
// online_department_employees, and changes every exact "EXT-ECE" reference.
//
// Dry run:  node tools/move_asha_to_online.mjs "<abs path>/tools/service-account.json"
// Apply:    node tools/move_asha_to_online.mjs "<abs path>/tools/service-account.json" --apply
import { createRequire } from 'node:module';
import { writeFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const require = createRequire(join(here, '..', 'functions', 'package.json'));
const { initializeApp, cert } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');

const keyFile = process.argv[2] || join(here, 'service-account.json');
const apply = process.argv.includes('--apply');
initializeApp({ credential: cert(require(keyFile)) });
const db = getFirestore();

const FROM = 'EXT-ECE';
const TO = '73';
const EMAIL = 'aashaece@mnj.com';
const DEPT = 'Online Department';
const SRC = `external_support_employees/${FROM}`;
const DST = `online_department_employees/${TO}`;

const src = await db.doc(SRC).get();
if (!src.exists) {
  console.log(`${SRC} does not exist (already moved?). Nothing to do.`);
  process.exit(0);
}
const old = src.data();
if (String(old.email || '').toLowerCase() !== EMAIL) {
  console.error(`${SRC} belongs to ${old.email}, not ${EMAIL}. Stopping.`);
  process.exit(1);
}
const clash = await db.doc(DST).get();
if (clash.exists) {
  console.error(`${DST} already exists (${clash.data().name}). Stopping so nothing is overwritten.`);
  process.exit(1);
}

// Replaces exact "EXT-ECE" values (strings, array items, map keys) anywhere in a value.
const swap = (v) => {
  if (v === FROM) return TO;
  if (Array.isArray(v)) return [...new Set(v.map(swap))];
  if (v && typeof v === 'object' && v.constructor === Object) {
    const o = {};
    for (const [k, x] of Object.entries(v)) o[k === FROM ? TO : k] = swap(x);
    return o;
  }
  return v;
};
const has = (v) => JSON.stringify(v).includes(`"${FROM}"`);

const writes = [];
writes.push(['set', DST, { ...swap(old), id: TO, empId: TO, empNo: TO, dept: DEPT, roleType: 'employee', roleCode: 'ECE' }]);
writes.push(['delete', SRC]);
writes.push(['update', `users/${EMAIL}`, { empId: TO, dept: DEPT, roleType: 'employee', role: 'employee' }]);

const backup = [{ path: SRC, data: old }];
const skip = new Set(['external_support_employees', 'users']);
for (const col of (await db.listCollections()).map((c) => c.id)) {
  if (skip.has(col)) continue;
  for (const d of (await db.collection(col).get()).docs) {
    const x = d.data();
    // Doc ids made from her id (push_tokens/EXT-ECE, DR-<date>-EXT-ECE) move too.
    const newId = d.id === FROM ? TO : d.id.endsWith(`-${FROM}`) ? d.id.slice(0, -FROM.length) + TO : null;
    const idMoves = newId !== null;
    if (!idMoves && !has(x)) continue;
    backup.push({ path: `${col}/${d.id}`, data: x });
    if (idMoves) {
      const y = swap(x);
      if (y.id === d.id) y.id = newId;
      writes.push(['set', `${col}/${newId}`, y]);
      writes.push(['delete', `${col}/${d.id}`]);
    } else {
      writes.push(['set', `${col}/${d.id}`, swap(x)]);
    }
  }
}
// Per-person daily report pages.
for (const day of (await db.collection('daily_reports').get()).docs) {
  const p = await day.ref.collection('people').doc(FROM).get();
  if (p.exists) {
    backup.push({ path: p.ref.path, data: p.data() });
    writes.push(['set', `daily_reports/${day.id}/people/${TO}`, swap(p.data())]);
    writes.push(['delete', p.ref.path]);
  }
}

for (const [op, p] of writes) console.log(apply ? '[write]' : '[dry-run]', op.padEnd(6), p);
if (!apply) {
  console.log(`\n${writes.length} changes. Run again with --apply to make them.`);
  process.exit(0);
}
mkdirSync(join(here, 'backups'), { recursive: true });
const file = join(here, 'backups', `asha_before_move_${new Date().toISOString().replace(/[:.]/g, '-')}.json`);
writeFileSync(file, JSON.stringify(backup, null, 2));
console.log(`Backup: ${file}`);

for (let i = 0; i < writes.length; i += 400) {
  const batch = db.batch();
  for (const [op, p, data] of writes.slice(i, i + 400)) {
    const ref = db.doc(p);
    if (op === 'set') batch.set(ref, data);
    else if (op === 'update') batch.update(ref, data);
    else batch.delete(ref);
  }
  await batch.commit();
}
console.log(`\nDone: ${writes.length} changes written.`);
process.exit(0);
