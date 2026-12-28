// Offline check of the Konar reminder rules (no Firebase needed):
//   node functions/konar_nudges_test.mjs
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const Module = require('module');
const orig = Module._load;
Module._load = function (req, ...rest) {
  if (req === 'firebase-admin/firestore') return { getFirestore: () => ({}) };
  if (req === 'firebase-functions/v2/scheduler') return { onSchedule: () => () => null };
  return orig.call(this, req, ...rest);
};
const { buildNudges } = require('./konar_nudges.js')._test;
let failures = 0;
const ok = (c, m) => { console.log(`${c ? 'PASS' : 'FAIL'}  ${m}`); if (!c) failures++; };

const now = new Date('2026-12-07T04:30:00Z'); // Monday 10:00 IST
const hour = 3600000;
const wf = (over) => ({ id: 'W1', title: 'Diwali reel', stepCount: 2, steps: {
  0: { title: 'Content Planning', assignees: ['33', 'EXT-VPE'], doneBy: { 33: 'x' }, needsPhoto: false, dueAt: new Date(now - 2 * hour).toISOString() },
  1: { title: 'Content Production', assignees: ['65'], doneBy: {} } }, ...over });
let out = buildNudges({ workflows: [wf()], leads: [], designs: [], acReports: [{ id: '2026-11-30' }], otmIds: ['OTM'], acIds: ['AC'], designerIds: ['OTM'] }, now);
ok(out.length === 1 && out[0].title.includes('Late'), 'a late step is nudged');
ok(out[0].targetEmpIds.includes('EXT-VPE') && !out[0].targetEmpIds.includes('33') && out[0].targetEmpIds.includes('OTM'),
  'only the people still pending (and the OTM) are nudged');

const shoot = wf({ steps: { 0: { title: 'Content Planning', assignees: ['33'], doneBy: { 33: 'x' }, needsPhoto: false },
  1: { title: 'Content Production', assignees: ['65', 'EXT-VPE'], doneBy: {}, dueAt: new Date(now.getTime() + 26 * hour).toISOString() } } });
out = buildNudges({ workflows: [shoot], leads: [], designs: [], acReports: [{ id: '2026-11-30' }], otmIds: [], acIds: [], designerIds: [] }, now);
ok(out.some((n) => n.title.startsWith('🎬 Shoot tomorrow')), 'shoot tomorrow: explain the script today');

out = buildNudges({ workflows: [], leads: [
  { id: 'L1', customerName: 'Priya', ownerId: '65', nextFollowUp: new Date(now - hour).toISOString(), label: 'Hot Lead' },
  { id: 'L2', customerName: 'Done', ownerId: '65', nextFollowUp: new Date(now - hour).toISOString(), orderId: 'WF-9' },
], designs: [], acReports: [{ id: '2026-11-30' }], otmIds: [], acIds: [], designerIds: [] }, now);
ok(out.length === 1 && out[0].targetEmpIds[0] === '65', 'a due follow-up goes to the lead owner (not converted ones)');

out = buildNudges({ workflows: [], leads: [], designs: [
  { id: 'D1', requirement: 'Banner', receivedAt: new Date(now - 25 * hour).toISOString(), status: 'new' },
  { id: 'D2', requirement: 'Fresh', receivedAt: new Date(now - 2 * hour).toISOString(), status: 'new' },
], acReports: [{ id: '2026-11-30' }], otmIds: [], acIds: [], designerIds: ['OTM', 'EXT-1'] }, now);
ok(out.length === 1 && out[0].title.includes('late') && out[0].targetEmpIds.length === 2, 'a design past 24 h goes to the designers');

out = buildNudges({ workflows: [], leads: [], designs: [], acReports: [], otmIds: [], acIds: ['AC'], designerIds: [] }, now);
ok(out.some((n) => n.title.includes('GTM Engineer weekly report')), 'Monday: missing AC report is asked for');
console.log(failures ? `\n${failures} FAILED` : '\nAll checks passed');
process.exit(failures ? 1 : 0);
