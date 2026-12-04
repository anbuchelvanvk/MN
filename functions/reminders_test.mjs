// Offline check of which reminders get a push:  node functions/reminders_test.mjs
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const Module = require('module');
const orig = Module._load;
Module._load = function (req, ...rest) {
  if (req === 'firebase-admin/firestore') return { getFirestore: () => ({}) };
  if (req === 'firebase-functions/v2/scheduler') return { onSchedule: () => () => null };
  return orig.call(this, req, ...rest);
};
const { duePushes } = require('./reminders.js')._test;
let failures = 0;
const ok = (c, m) => { console.log(`${c ? 'PASS' : 'FAIL'}  ${m}`); if (!c) failures++; };
const now = Date.UTC(2026, 11, 4, 10, 0);
const min = 60000;
const out = duePushes([
  { id: 'A', empId: '65', title: 'Call Priya', atMs: now - min, status: 'scheduled' },
  { id: 'B', empId: '65', title: 'Later', atMs: now + 10 * min, status: 'scheduled' },
  { id: 'C', empId: '65', title: 'Closed', atMs: now - min, status: 'done' },
  { id: 'D', empId: '65', title: 'Pushed', atMs: now - min, status: 'ringing', pushedAtMs: now - min },
  { id: 'E', empId: '65', title: 'Reset after push', atMs: now - min, status: 'scheduled', pushedAtMs: now - 60 * min },
  { id: 'F', empId: '65', title: 'Too old', atMs: now - 7 * 3600e3, status: 'scheduled' },
], now);
ok(out.map((p) => p.reminderId).join(',') === 'A,E', 'only due, open, not-yet-pushed reminders are pushed');
ok(out[0].notice.targetEmpIds[0] === '65' && out[0].notice.title.includes('Call Priya'), 'the push goes to the owner with the title');
ok(out[0].notice.id === `REMIND-A-${now - min}`, 'one notice id per reminder time (never sent twice)');
console.log(failures ? `\n${failures} FAILED` : '\nAll checks passed');
process.exit(failures ? 1 : 0);
