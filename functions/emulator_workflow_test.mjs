// Local check of the new collections against the REAL firestore.rules, using
// the Firebase emulators only (auth + firestore). Each person signs in and
// writes through the Firestore REST API with their own token, exactly like the
// app does, so the security rules decide. Run with:
//   firebase emulators:exec --only auth,firestore --project demo-mnfamily "node functions/emulator_workflow_test.mjs"
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');

const PROJECT = process.env.GCLOUD_PROJECT || 'demo-mnfamily';
process.env.FIRESTORE_EMULATOR_HOST ||= '127.0.0.1:8080';
process.env.FIREBASE_AUTH_EMULATOR_HOST ||= '127.0.0.1:9099';
if (!PROJECT.startsWith('demo-')) throw new Error('Use a demo- project id with the emulators');
initializeApp({ projectId: PROJECT });
const db = getFirestore();
const AUTH = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const FS = `http://127.0.0.1:8080/v1/projects/${PROJECT}/databases/(default)/documents`;

let failures = 0;
const ok = (cond, msg) => { console.log(`${cond ? 'PASS' : 'FAIL'}  ${msg}`); if (!cond) failures++; };

// JSON -> Firestore REST value
const val = (v) => {
  if (v === null) return { nullValue: null };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(val) } };
  if (typeof v === 'object') return { mapValue: { fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, val(x)])) } };
  if (typeof v === 'number') return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === 'boolean') return { booleanValue: v };
  return { stringValue: String(v) };
};
const quote = (seg) => (/^[A-Za-z_][A-Za-z0-9_]*$/.test(seg) ? seg : '`' + seg + '`');
const path = (dotted) => dotted.split('.').map(quote).join('.');

async function signIn(email, password) {
  const r = await fetch(`${AUTH}/accounts:signInWithPassword?key=fake`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  return (await r.json()).idToken;
}
/** Set (or merge-update with [mask]) a document as the signed-in person. */
async function write(token, docPath, data, mask) {
  const qs = mask ? '?' + mask.map((m) => `updateMask.fieldPaths=${encodeURIComponent(path(m))}`).join('&') : '';
  let fields = data;
  if (mask) {
    // nested object for the masked paths
    fields = {};
    for (const m of mask) {
      const parts = m.split('.');
      let cur = fields;
      parts.slice(0, -1).forEach((p) => { cur = cur[p] ||= {}; });
      cur[parts.at(-1)] = data[m];
    }
  }
  const r = await fetch(`${FS}/${docPath}${qs}`, {
    method: 'PATCH',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
    body: JSON.stringify({ fields: Object.fromEntries(Object.entries(fields).map(([k, x]) => [k, val(x)])) }),
  });
  return r.status;
}
async function del(token, docPath) {
  const r = await fetch(`${FS}/${docPath}`, { method: 'DELETE', headers: { Authorization: `Bearer ${token}` } });
  return r.status;
}
async function read(token, docPath) {
  const r = await fetch(`${FS}/${docPath}`, { headers: token ? { Authorization: `Bearer ${token}` } : {} });
  return r.status;
}

// --- seed people (as the app has them) ---
const people = [
  { email: 'praveenkumarotm@mnj.com', empId: 'MN-TL1002', roleType: 'team_lead', roleCode: 'OTM' },
  { email: 'mithraassvpe@mnj.com', empId: '33', roleType: 'employee', roleCode: 'Ass.VPE' },
  { email: 'aravindasamyvpe@mnj.com', empId: 'EXT-VPE', roleType: 'external_support', roleCode: 'VPE' },
  { email: 'kaaviyaos1@mnj.com', empId: '65', roleType: 'employee', roleCode: 'OS1' },
  { email: 'ceoofmn@mnjpark.com', empId: 'MN-CEO01', roleType: 'ceo', roleCode: 'CEO' },
  { email: 'gokulakrishnanosh@mnj.com', empId: '6', roleType: 'employee', roleCode: 'OSH' },
  { email: 'midhunkumarac@mnj.com', empId: 'EXT-AC', roleType: 'external_support', roleCode: 'AC' },
];
const tok = {};
for (const p of people) {
  try { await getAuth().createUser({ email: p.email, password: 'test-pass-123' }); } catch (_) {}
  await db.collection('users').doc(p.email).set({ empId: p.empId, roleType: p.roleType, roleCode: p.roleCode });
  tok[p.empId] = await signIn(p.email, 'test-pass-123');
}

// --- workflow, as the app's Workflow.toMap() writes it ---
const wf = {
  id: 'WF-1', templateKey: 'content_reel', title: 'Diwali reel', note: '',
  createdBy: 'MN-TL1002', createdByName: 'Praveenkumar M', createdAt: new Date().toISOString(),
  steps: {
    0: { title: 'Content Planning', items: ['Product selection'], assignees: ['33', 'EXT-VPE'], doneBy: {} },
    1: { title: 'Content Production', items: ['Shoot'], assignees: ['EXT-VPE', '65'], doneBy: {} },
  },
  stepCount: 2, memberIds: ['33', 'EXT-VPE', '65'],
};
ok(await write(tok['65'], 'workflows/WF-X', wf) === 403, 'staff (OS1) cannot start a workflow');
ok(await write(tok['MN-TL1002'], 'workflows/WF-1', wf) === 200, 'OTM starts a workflow');
ok(await read(tok['33'], 'workflows/WF-1') === 200, 'a member reads it');
ok(await write(tok['33'], 'workflows/WF-1', { 'steps.0.doneBy.33': '2026-12-01T10:00:00Z' }, ['steps.0.doneBy.33']) === 200,
  'Mithra ticks her part (one-field update)');
ok(await write(tok['EXT-VPE'], 'workflows/WF-1', { 'steps.0.doneBy.EXT-VPE': '2026-12-01T10:05:00Z' }, ['steps.0.doneBy.EXT-VPE']) === 200,
  'Aravinda (outside support) ticks his part');
const saved = (await db.collection('workflows').doc('WF-1').get()).data();
ok(Object.keys(saved.steps['0'].doneBy).sort().join(',') === '33,EXT-VPE', 'both ticks are stored side by side');
ok(saved.steps['1'].assignees.join(',') === 'EXT-VPE,65', 'step 2 untouched');
const outsider = { email: 'nishaos2@mnj.com', empId: '67' };
try { await getAuth().createUser({ email: outsider.email, password: 'test-pass-123' }); } catch (_) {}
await db.collection('users').doc(outsider.email).set({ empId: '67', roleType: 'employee', roleCode: 'OS2' });
tok['67'] = await signIn(outsider.email, 'test-pass-123');
ok(await write(tok['67'], 'workflows/WF-1', { 'steps.1.doneBy.67': 'x' }, ['steps.1.doneBy.67']) === 403,
  'someone not on the workflow cannot tick');
ok(await write(tok['MN-TL1002'], 'workflows/WF-1', { ...wf, title: 'Diwali reel v2' }) === 200, 'OTM edits the steps');
ok(await write(tok['MN-CEO01'], 'workflows/WF-2', { ...wf, id: 'WF-2' }) === 200, 'CEO starts a workflow');

// --- the other new collections ---
ok(await write(tok['65'], 'task_ticks/65_2026-12-01', { empId: '65', date: '2026-12-01', ticks: { 'T-1': { s: 'done' } } }) === 200,
  'a person saves their own ticks');
ok(await write(tok['65'], 'task_ticks/33_2026-12-01', { empId: '33', date: '2026-12-01', ticks: {} }) === 403,
  "nobody saves someone else's ticks");
ok(await write(tok['65'], 'push_tokens/65', { tokens: ['t1'], muted: ['DAILY_REPORTS'] }) === 200, 'own push token and mutes');
ok(await write(tok['65'], 'push_tokens/33', { tokens: ['t2'] }) === 403, "nobody writes someone else's push token");
ok(await write(tok['65'], 'daily_reports/2026-12-01/people/65', { empId: '65', tasks: [] }) === 200, 'own day summary for the 9 PM report');
ok(await write(tok['65'], 'daily_reports/2026-12-01/people/33', { empId: '33', tasks: [] }) === 403, "nobody writes someone else's day summary");
ok(await write(tok['MN-TL1002'], 'app_settings/opening_quote', { text: 'Shine', author: '' }) === 200, 'OTM sets the opening quote');
ok(await write(tok['65'], 'app_settings/opening_quote', { text: 'x', author: '' }) === 403, 'staff cannot set the quote');
ok(await read(null, 'app_settings/opening_quote') === 200, 'anyone can read the quote (opening screen, before sign-in)');

// --- records that used to live on one phone only ---
ok(await write(tok['33'], 'media_assets/M-1', { id: 'M-1', creatorId: '33', title: 'Reel', status: 'pending_review' }) === 200,
  'Mithra submits a reel for review');
ok(await write(tok['65'], 'media_assets/M-2', { id: 'M-2', creatorId: '33', title: 'Fake' }) === 403,
  "nobody submits in someone else's name");
ok(await write(tok['MN-CEO01'], 'media_assets/M-1', { id: 'M-1', creatorId: '33', title: 'Reel', status: 'approved_by_ceo' }) === 200,
  'the CEO reviews it');
ok(await write(tok['65'], 'blockers/BLK-1', { id: 'BLK-1', issue: 'Waiting for photos', status: 'active' }) === 200, 'staff raise a blocker');
ok(await write(tok['33'], 'blockers/BLK-1', { id: 'BLK-1', issue: 'Waiting for photos', status: 'resolved' }) === 200,
  'another department responds and resolves it');
ok(await write(tok['65'], 'readiness_gate/2026-12-01', { depts: [] }) === 200, 'staff sign the readiness gate');
ok(await write(tok['65'], 'attendance_overrides/2026-12-01', { marks: { 33: { state: 'absent' } } }) === 403,
  'staff cannot mark someone absent');
ok(await write(tok['MN-TL1002'], 'attendance_overrides/2026-12-01', { marks: { 33: { state: 'absent' } } }) === 200,
  'a team lead marks someone absent');
ok(await read(tok['65'], 'attendance_overrides/2026-12-01') === 200, 'everyone signed in reads the marks');
ok(await write(tok['65'], 'personal_todos/TODO-9', { id: 'TODO-9', empId: '65', title: 'Shoot', status: 'pending',
  forDate: '2026-12-03', misses: [{ on: '2026-12-01', to: '2026-12-03', reason: 'Model unavailable' }] }) === 200,
  'a "not completed" reason is saved on the to-do');

// --- workflow step comments and photos ---
ok(await write(tok['33'], 'workflows/WF-1', {
  'steps.0.doneBy.33': '2026-12-02T10:00:00Z', 'steps.0.notes.33': 'Shot done', 'steps.0.photos.33': true,
}, ['steps.0.doneBy.33', 'steps.0.notes.33', 'steps.0.photos.33']) === 200, 'a member saves their comment and photo mark');
ok(await write(tok['33'], 'workflow_photos/WF-1_0_33', { workflowId: 'WF-1', step: 0, empId: '33', dataUrl: 'data:image/jpeg;base64,AA' }) === 200,
  'a member saves their own step photo');
ok(await write(tok['33'], 'workflow_photos/WF-1_0_65', { workflowId: 'WF-1', step: 0, empId: '65', dataUrl: 'x' }) === 403,
  "nobody saves a photo in someone else's name");
ok(await read(tok['MN-CEO01'], 'workflow_photos/WF-1_0_33') === 200, 'the CEO sees the step photo');

// --- Konar online-team records ---
ok(await write(tok['65'], 'workflows/WF-X2', { ...wf, id: 'WF-X2', kind: 'order', createdBy: '65' }) === 403,
  'staff cannot start a workflow, not even an "order" one');
ok(await write(tok['MN-TL1002'], 'workflows/WF-DEL', { ...wf, id: 'WF-DEL' }) === 200, 'OTM starts one more');
ok(await del(tok['65'], 'workflows/WF-DEL') === 403, 'staff cannot delete a connected to-do');
ok(await del(tok['MN-TL1002'], 'workflows/WF-DEL') === 200, 'the OTM deletes a connected to-do');

ok(await write(tok['65'], 'leads/LEAD-1', { id: 'LEAD-1', createdBy: '65', ownerId: '65', customerName: 'Priya', label: 'New Lead' }) === 200,
  'OS1 adds a lead');
ok(await write(tok['65'], 'leads/LEAD-2', { id: 'LEAD-2', createdBy: '6', ownerId: '6', customerName: 'X' }) === 403,
  "nobody adds a lead in someone else's name");
ok(await write(tok['6'], 'leads/LEAD-1', { id: 'LEAD-1', createdBy: '65', ownerId: '65', customerName: 'Priya', label: 'Hot Lead' }) === 200,
  'the OSH relabels / assigns a lead');
ok(await write(tok['33'], 'leads/LEAD-1', { id: 'LEAD-1', createdBy: '65', ownerId: '33', customerName: 'Priya' }) === 403,
  'someone else cannot take over a lead');

ok(await write(tok['65'], 'customer_contacts/LEAD-1', { id: 'LEAD-1', phone: '9876543210', ownerIds: ['65'] }) === 200,
  "the lead owner saves the customer's phone");
ok(await read(tok['65'], 'customer_contacts/LEAD-1') === 200, 'the owner reads the phone');
ok(await read(tok['6'], 'customer_contacts/LEAD-1') === 200, 'the OSH reads the phone');
ok(await read(tok['MN-CEO01'], 'customer_contacts/LEAD-1') === 200, 'the CEO reads the phone');
ok(await read(tok['33'], 'customer_contacts/LEAD-1') === 403, 'others cannot read the phone');

ok(await write(tok['MN-TL1002'], 'recurring_duties/D-1', { id: 'D-1', name: 'Gold rate', ownerIds: ['65'], times: ['10:30 AM'] }) === 200,
  'OTM sets a duty');
ok(await write(tok['65'], 'recurring_duties/D-2', { id: 'D-2', name: 'x' }) === 403, 'staff cannot set duties');
ok(await write(tok['65'], 'personal_todos/DUTY-D-1-2026-12-02-1030AM', { id: 'DUTY-D-1-2026-12-02-1030AM', empId: '65',
  title: 'Gold rate', status: 'pending', category: 'Konar duty' }) === 200, "a duty becomes the owner's to-do");

ok(await write(tok['MN-TL1002'], 'media_assets/MEDIA-WF-1', { id: 'MEDIA-WF-1', creatorId: 'MN-TL1002', status: 'approved_by_ceo', category: 'Content Reel' }) === 200,
  'a finished content workflow adds its asset to Media Review (Asset Master stock)');
ok(await write(tok['33'], 'design_requests/DSN-1', { id: 'DSN-1', requesterId: '33', requirement: 'Diwali banner' }) === 200,
  'anyone asks for a design in their own name');
ok(await write(tok['33'], 'design_requests/DSN-2', { id: 'DSN-2', requesterId: '65', requirement: 'x' }) === 403,
  "nobody asks in someone else's name");
ok(await write(tok['MN-TL1002'], 'design_requests/DSN-1', { id: 'DSN-1', requesterId: '33', status: 'delivered' }) === 200,
  'a designer delivers');

ok(await write(tok['EXT-AC'], 'ac_reports/2026-11-30', { id: '2026-11-30', rows: [] }) === 200, 'AC submits the weekly report');
ok(await write(tok['65'], 'ac_reports/2026-11-30', { id: '2026-11-30', rows: [] }) === 403, 'staff cannot write the AC report');
ok(await write(tok['MN-TL1002'], 'app_settings/konar', { targets: { content_reels: 30 } }) === 200, 'OTM sets the targets');
ok(await write(tok['65'], 'app_settings/konar', { targets: {} }) === 403, 'staff cannot change the targets');
ok(await read(tok['65'], 'app_settings/konar') === 200, 'everyone signed in reads the targets');
ok(await write(tok['MN-TL1002'], 'workflow_templates/saved_1', { key: 'saved_1', name: 'Reel + model', steps: [] }) === 200,
  'OTM saves a template');
ok(await write(tok['65'], 'workflow_templates/saved_2', { key: 'saved_2' }) === 403, 'staff cannot save templates');

// --- tightened rules (audit) ---
ok(await write(tok['65'], 'company_notifications/N-1', { id: 'N-1', title: 'Hello', content: 'x', senderEmpId: '65', likedStaffIds: [] }) === 200,
  'staff post a notice');
ok(await write(tok['33'], 'company_notifications/N-1', { likedStaffIds: ['33'] }, ['likedStaffIds']) === 200, 'others like it');
ok(await write(tok['33'], 'company_notifications/N-1', { title: 'Changed' }, ['title']) === 403, "others cannot change someone's notice");
ok(await write(tok['65'], 'company_notifications/N-1', { title: 'Fixed typo' }, ['title']) === 200, 'the sender can edit their notice');
ok(await write(tok['65'], 'social_causes/S-1', { id: 'S-1', empId: '65', title: 'Food', status: 'pending' }) === 200, 'a good deed is added as pending');
ok(await write(tok['65'], 'social_causes/S-2', { id: 'S-2', empId: '65', title: 'Food', status: 'approved' }) === 403, 'nobody adds one already approved');
ok(await write(tok['65'], 'social_causes/S-1', { status: 'approved' }, ['status']) === 403, 'nobody approves their own good deed');
ok(await write(tok['65'], 'social_causes/S-1', { title: 'Food donation' }, ['title']) === 200, 'the owner edits the details');
ok(await write(tok['33'], 'social_causes/S-1', { likedEmpIds: ['33'], heartsCount: 1 }, ['likedEmpIds', 'heartsCount']) === 200, 'others heart it');
ok(await write(tok['33'], 'social_causes/S-1', { title: 'Hijack' }, ['title']) === 403, "others cannot edit someone's good deed");
ok(await write(tok['MN-CEO01'], 'social_causes/S-1', { status: 'approved' }, ['status']) === 200, 'the CEO approves it');
ok(await write(tok['33'], 'design_requests/DSN-1', { teamRating: 5 }, ['teamRating']) === 200, 'the requester rates the design');
ok(await write(tok['33'], 'design_requests/DSN-1', { status: 'new' }, ['status']) === 403, 'the requester cannot change its status');
ok(await write(tok['65'], 'design_requests/DSN-1', { teamRating: 1 }, ['teamRating']) === 403, "staff cannot rate someone else's design");
ok(await write(tok['EXT-VPE'], 'design_requests/DSN-1', { status: 'in_progress' }, ['status']) === 200, 'outside support (designers) work on it');

// --- reminders (private) ---
ok(await write(tok['65'], 'reminders/R-1', { id: 'R-1', empId: '65', title: 'Call Priya', atMs: Date.now() + 60000, status: 'scheduled' }) === 200,
  'staff set their own reminder');
ok(await write(tok['65'], 'reminders/R-2', { id: 'R-2', empId: '33', title: 'x', atMs: 1 }) === 403, "nobody sets a reminder for someone else");
ok(await read(tok['65'], 'reminders/R-1') === 200, 'the owner reads it');
ok(await read(tok['33'], 'reminders/R-1') === 403, "others cannot read someone's reminder");
ok(await read(tok['MN-CEO01'], 'reminders/R-1') === 403, 'not even the CEO (it is private)');
ok(await write(tok['65'], 'reminders/R-1', { status: 'done' }, ['status']) === 200, 'the owner closes it');

console.log(failures ? `\n${failures} check(s) FAILED` : '\nAll checks passed');
process.exit(failures ? 1 : 0);
