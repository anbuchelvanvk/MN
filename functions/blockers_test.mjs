// Offline check of the overdue blocker notices:  node functions/blockers_test.mjs
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const Module = require('module');
const orig = Module._load;
Module._load = function (req, ...rest) {
  if (req === 'firebase-admin/firestore') return { getFirestore: () => ({}) };
  if (req === 'firebase-functions/v2/scheduler') return { onSchedule: () => () => null };
  return orig.call(this, req, ...rest);
};
const { overdueNotices } = require('./blockers.js');
let failures = 0;
const ok = (c, m) => { console.log(`${c ? 'PASS' : 'FAIL'}  ${m}`); if (!c) failures++; };
const now = Date.UTC(2026, 11, 6, 10, 0);
const base = { blockingDept: 'Administration Department', issue: 'Need packing boxes', slaDue: '6 Dec, 3:00 PM',
  notifyEmpIds: ['4', '50', '55'], raisedByEmpId: '65', status: 'active' };
const out = overdueNotices([
  { ...base, id: 'A', dueAtMs: now - 60000 },
  { ...base, id: 'B', dueAtMs: now + 60000 },
  { ...base, id: 'C', dueAtMs: now - 60000, status: 'resolved' },
  { ...base, id: 'D', dueAtMs: now - 60000, lateNotified: true },
  { ...base, id: 'E' },
], ['MN-CEO01'], now);
ok(out.length === 1 && out[0].blockerId === 'A', 'only the open, past-due, not yet told ticket');
ok(out[0].notice.id === 'NOTIF-BLKLATE-A', 'fixed notice id (one push only)');
const t = out[0].notice.targetEmpIds;
ok(['4', '50', '55', 'MN-CEO01', '65'].every((x) => t.includes(x)), 'department, lead, CEO and raiser are told');
ok(out[0].notice.content.includes('must answer why'), 'asks them to answer why');
if (failures) { console.log(`${failures} failed`); process.exit(1); }
console.log('All blocker checks passed');
