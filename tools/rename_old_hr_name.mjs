// Renames the old HR name "Mohankumar G" to "Bharathi Raja V" in notices and
// chat messages. Dry run by default; with --apply it first backs up every
// changed field to tools/backups, then writes.
// Usage: NODE_PATH=functions/node_modules node tools/rename_old_hr_name.mjs <service-account.json> [--apply]
import { initializeApp, cert } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { readFileSync, writeFileSync, mkdirSync } from 'fs';

initializeApp({ credential: cert(JSON.parse(readFileSync(process.argv[2]))) });
const apply = process.argv.includes('--apply');
const db = getFirestore();
const OLD = /Mohankumar G/g;
const NEW = 'Bharathi Raja V';
const fix = (v) => (typeof v === 'string'
  ? v.replace(OLD, NEW)
  : Array.isArray(v)
    ? v.map(fix)
    : v && typeof v === 'object' && !v.toDate
      ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, fix(x)]))
      : v);

const found = [];
for (const col of ['company_notifications', 'mn_team_chats', 'personal_todos', 'social_causes', 'blockers', 'workflows']) {
  for (const d of (await db.collection(col).get()).docs) {
    const data = d.data();
    if (!/Mohankumar G/.test(JSON.stringify(data))) continue;
    const changed = {};
    for (const [k, v] of Object.entries(data)) {
      const n = fix(v);
      if (JSON.stringify(n) !== JSON.stringify(v)) changed[k] = n;
    }
    found.push({ ref: d.ref, col, id: d.id, changed, before: Object.fromEntries(Object.keys(changed).map((k) => [k, data[k]])) });
    console.log(col, d.id, Object.keys(changed).join(','));
  }
}
if (!apply) {
  console.log(`Dry run: ${found.length} docs would change. Add --apply to write.`);
  process.exit(0);
}
mkdirSync('tools/backups', { recursive: true });
const file = `tools/backups/old_hr_name_${Date.now()}.json`;
writeFileSync(file, JSON.stringify(found.map(({ col, id, before }) => ({ col, id, before })), null, 1));
for (const f of found) await f.ref.set(f.changed, { merge: true });
console.log(`Applied to ${found.length} docs. Backup: ${file}`);
