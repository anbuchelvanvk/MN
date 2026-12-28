// Who gets into the Daily Reports group, against the emulator (no real data):
//   firebase emulators:exec --only firestore --project demo-mnfamily "node functions/daily_report_people_test.mjs"
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const PROJECT = process.env.GCLOUD_PROJECT || 'demo-mnfamily';
process.env.FIRESTORE_EMULATOR_HOST ||= '127.0.0.1:8080';
if (!PROJECT.startsWith('demo-')) throw new Error('Use a demo- project id with the emulators');
initializeApp({ projectId: PROJECT });
const db = getFirestore();
// Alerts are recorded, not sent.
const messaging = require('firebase-admin/messaging');
const rung = [];
messaging.getMessaging().constructor.prototype.sendEachForMulticast = async (m) => {
  rung.push(...m.tokens);
  return { successCount: m.tokens.length, failureCount: 0, responses: m.tokens.map(() => ({ success: true })) };
};
const { postDailyReports } = require('./daily_report.js')._test;
let failures = 0;
const ok = (c, m) => { console.log(`${c ? 'PASS' : 'FAIL'}  ${m}`); if (!c) failures++; };

const old = await db.collection('mn_team_chats').get();
await Promise.all(old.docs.map((d) => d.ref.delete()));
await db.doc('app_settings/daily_report_people').delete();
const people = { 'MN-CEO01': 'ceo', R33: 'employee', 'EXT-CC': 'employee', 'EXT-DVP': 'employee', 'EXT-OSS': 'employee', 'EXT-AC': 'employee' };
for (const [id, roleType] of Object.entries(people)) {
  await db.doc(`drtest_employees/${id}`).set({ id, name: id, roleType, role: 'Staff' });
  await db.doc(`push_tokens/${id}`).set({ tokens: [`tok-${id}`] });
}
const run = async () => {
  for (const d of (await db.collection('mn_team_chats').get()).docs) await d.ref.delete();
  rung.length = 0;
  await postDailyReports();
  const ids = (await db.collection('mn_team_chats').get()).docs.map((d) => d.get('reportFor'));
  return { has: (id) => ids.includes(id), rang: (id) => rung.includes(`tok-${id}`) };
};
let r = await run();
ok(r.has('R33') && r.has('EXT-AC'), 'the others still get a report');
ok(!r.has('EXT-CC') && !r.has('EXT-DVP') && !r.has('EXT-OSS'), 'no report about the three taken out');
ok(r.rang('R33') && r.rang('MN-CEO01'), 'the others and the CEO are alerted');
ok(!r.rang('EXT-CC') && !r.rang('EXT-DVP') && !r.rang('EXT-OSS'), 'the three are not');
await db.doc('app_settings/daily_report_people').set({ removed: ['R33'] });
r = await run();
ok(r.has('EXT-CC') && r.rang('EXT-CC'), 'added back: in again');
ok(!r.has('R33') && !r.rang('R33'), 'and someone else can be taken out');
console.log(failures ? `${failures} FAILED` : 'ALL PASSED');
process.exit(failures ? 1 : 0);
