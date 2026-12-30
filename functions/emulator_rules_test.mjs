// Security-rule checks against the Firebase emulators (no real data):
//   firebase emulators:exec --only auth,firestore --project demo-mnfamily "node functions/emulator_rules_test.mjs"
// Each check signs in as a staff member (or nobody) and tries a write or a
// read through the Firestore REST API, the same way a phone would.
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');

const PROJECT = process.env.GCLOUD_PROJECT || 'demo-mnfamily';
process.env.FIRESTORE_EMULATOR_HOST ||= '127.0.0.1:8080';
process.env.FIREBASE_AUTH_EMULATOR_HOST ||= '127.0.0.1:9099';
if (!PROJECT.startsWith('demo-')) throw new Error('Use a demo- project id with the emulators');
const FS = `http://${process.env.FIRESTORE_EMULATOR_HOST}/v1/projects/${PROJECT}/databases/(default)/documents`;
const AUTH = `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1`;
initializeApp({ projectId: PROJECT });
const db = getFirestore();

let failures = 0;
const ok = (c, m) => { console.log(`${c ? 'PASS' : 'FAIL'}  ${m}`); if (!c) failures++; };

// ------------------------------------------------------------- helpers
function enc(v) {
  if (v === null || v === undefined) return { nullValue: null };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') return Number.isInteger(v) ? { integerValue: String(v) } : { doubleValue: v };
  if (typeof v === 'string') return { stringValue: v };
  if (Array.isArray(v)) return { arrayValue: { values: v.map(enc) } };
  return { mapValue: { fields: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, enc(x)])) } };
}
async function signIn(email) {
  const r = await fetch(`${AUTH}/accounts:signInWithPassword?key=fake`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password: 'pass1234', returnSecureToken: true }),
  });
  const j = await r.json();
  if (!j.idToken) throw new Error(`sign-in failed for ${email}: ${JSON.stringify(j)}`);
  return j.idToken;
}
const headers = (token) => ({ 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) });
/** Partial update of [fields] (dotted paths allowed in [paths]). */
async function update(token, path, fields, paths = Object.keys(fields)) {
  const mask = paths.map((p) => `updateMask.fieldPaths=${encodeURIComponent(p)}`).join('&');
  const nested = {};
  for (const [k, v] of Object.entries(fields)) {
    const parts = k.split('.');
    let at = nested;
    for (const p of parts.slice(0, -1)) at = (at[p] ||= {});
    at[parts.at(-1)] = v;
  }
  const r = await fetch(`${FS}/${path}?${mask}&currentDocument.exists=true`, {
    method: 'PATCH', headers: headers(token),
    body: JSON.stringify({ fields: Object.fromEntries(Object.entries(nested).map(([k, x]) => [k, enc(x)])) }),
  });
  if (process.env.RULES_DEBUG && r.status !== 200) console.log('   ', r.status, (await r.text()).slice(0, 300));
  return r.status === 200;
}
async function create(token, path, fields) {
  const r = await fetch(`${FS}/${path}?currentDocument.exists=false`, {
    method: 'PATCH', headers: headers(token),
    body: JSON.stringify({ fields: Object.fromEntries(Object.entries(fields).map(([k, x]) => [k, enc(x)])) }),
  });
  return r.status === 200;
}
async function remove(token, path) {
  const r = await fetch(`${FS}/${path}`, { method: 'DELETE', headers: headers(token) });
  return r.status === 200;
}
async function read(token, path) {
  const r = await fetch(`${FS}/${path}`, { headers: headers(token) });
  return r.status === 200;
}

// ------------------------------------------------------------- seed
const ONLINE = 'online_department_employees';
const OFFLINE = 'offline_department_employees';
const people = [
  { email: 'hr@mnj.com', empId: '50', roleType: 'hr', dept: 'Administration', col: 'administration_employees' },
  { email: 'e1@test.com', empId: 'E1', roleType: 'employee', dept: 'Online Department', col: ONLINE },
  { email: 'e2@test.com', empId: 'E2', roleType: 'employee', dept: 'Online Department', col: ONLINE },
  { email: 'e3@test.com', empId: 'E3', roleType: 'employee', dept: 'Online Department', col: ONLINE, perk: true },
  { email: 'lead.on@test.com', empId: 'L2', roleType: 'team_lead', dept: 'Online Department', col: ONLINE },
  { email: 'lead.off@test.com', empId: 'L1', roleType: 'team_lead', dept: 'Offline Department', col: OFFLINE },
];
for (const p of people) {
  await getAuth().createUser({ email: p.email, password: 'pass1234' });
  await db.doc(`users/${p.email}`).set({ empId: p.empId, roleType: p.roleType, dept: p.dept, collection: p.col });
  await db.doc(`${p.col}/${p.empId}`).set({
    id: p.empId, name: p.empId, dept: p.dept, role: p.roleType, email: p.email,
    permissions: { canApproveSocialCauses: p.perk === true },
  });
}
// Firebase accounts that are not staff (no users/{email}).
await getAuth().createUser({ email: 'stranger@evil.com', password: 'pass1234' });
await getAuth().createUser({ email: 'ceoofmn@mnjpark.com', password: 'pass1234' });

const PARCEL = 'purchase_inwards/MN-PCL-261215-AB12';
await db.doc(PARCEL).set({ stage: 'receipts', receipts: { E1: { H1: { answer: '' } } }, createdBy: '50' });
await db.doc('customer_contacts/LEAD1').set({ ownerIds: ['E1'], phone: '9999999999' });
await db.doc('social_causes/C1').set({ empId: 'E1', status: 'pending', heartsCount: 0, likedEmpIds: [] });
await db.doc('workflows/W1').set({ createdBy: 'L2', memberIds: ['E1'], steps: { 0: { doneBy: {} } }, templateKey: 'product_reel' });
await db.doc('daily_reports/2026-12-15').set({ postedAt: 'x' });

const T = {};
for (const p of people) T[p.empId] = await signIn(p.email);
T.stranger = await signIn('stranger@evil.com');
T.fakeCeo = await signIn('ceoofmn@mnjpark.com');

// ------------------------------------------------------------- checks
// 1. Parcels
ok(!(await update(null, PARCEL, { stage: 'completed', receipts: { E1: { H1: { answer: '' } } } })), 'signed-out phone cannot move a parcel');
ok(!(await update(T.E2, PARCEL, { stage: 'completed' })), 'staff cannot move a parcel without answering a receipt');
ok(!(await update(T.E1, PARCEL, { 'receipts.E1': { H1: { answer: 'yes' } }, stage: 'completed' }, ['receipts.E1', 'stage'])), 'a receipt answer cannot complete a parcel');
ok(!(await update(T.E2, PARCEL, { 'receipts.E1': { H1: { answer: 'yes' } }, stage: 'floor' }, ['receipts.E1', 'stage'])), 'staff cannot answer someone else\'s receipt');
ok(await update(T.E1, PARCEL, { 'receipts.E1': { H1: { answer: 'yes' } }, stage: 'floor' }, ['receipts.E1', 'stage']), 'the person given products answers their receipt');

// 6. Accounts that are not staff
ok(!(await read(T.stranger, `${ONLINE}/E1`)), 'a non-staff Firebase account cannot read staff records');
ok(!(await read(T.stranger, 'users/e1@test.com')), 'a non-staff account cannot read the login list');
ok(await read(T.E2, `${ONLINE}/E1`), 'staff still read the staff directory');

// 9. Leadership emails are not trusted on their own
ok(!(await create(T.fakeCeo, 'departments/HACK', { name: 'x' })), 'the CEO address without a CEO record is not the CEO');
ok(await create(T['50'], 'departments/NEW', { name: 'New' }), 'HR (from users/{email}) still manages departments');

// 4. Notices carry their real sender
ok(!(await create(T.E2, 'company_notifications/N1', { title: 'From the CEO', content: 'x', senderEmpId: 'MN-CEO01' })), 'staff cannot send a notice as someone else');
ok(!(await create(T.E2, 'company_notifications/N2', { title: 'x', content: 'x' })), 'a notice without its sender is refused');
ok(await create(T.E2, 'company_notifications/N3', { title: 'x', content: 'x', senderEmpId: 'E2' }), 'staff send a notice in their own name');
ok(!(await create(T.E2, 'company_notifications/N4', { title: 'Workforce Notice: Staff Relieved', content: 'Ravi (EMP #4) has been officially relieved from MN Jewel Park.', senderEmpId: 'E2' })), 'a "staff relieved" notice is refused');
ok(!(await create(T.E2, 'company_notifications/N5', { title: 'Welcome', content: 'Ravi : OS3 has been added to the group and is now a part of MN Family!', senderEmpId: 'E2' })), 'a "joined" notice is refused');
ok(await create(T.E2, 'company_notifications/N6', { title: 'Relief fund', content: 'Flood relief collection on Friday', senderEmpId: 'E2' }), 'other notices that mention relief still go through');

// 5. Customer numbers
ok(!(await update(T.E2, 'customer_contacts/LEAD1', { ownerIds: ['E1', 'E2'] })), 'staff cannot add themselves to a customer contact');
ok(!(await read(T.E2, 'customer_contacts/LEAD1')), 'staff not on a contact cannot read it');
ok(await update(T.E1, 'customer_contacts/LEAD1', { phone: '8888888888' }), 'the owner still updates the contact');

// 7. Good deeds
ok(!(await update(T.E2, 'social_causes/C1', { status: 'approved', approvedByName: 'E2' })), 'a colleague without the perk cannot approve');
ok(await update(T.E2, 'social_causes/C1', { heartsCount: 1, likedEmpIds: ['E2'] }), 'a colleague can still give a heart');
ok(await update(T.E3, 'social_causes/C1', { status: 'approved', approvedByName: 'E3' }), 'staff with the approve perk approve');

// 8. Leads and workflows
ok(!(await update(T.L1, `${ONLINE}/E1`, { trainingAgenda: 'x' })), 'a lead cannot edit another department\'s staff');
ok(await update(T.L2, `${ONLINE}/E1`, { trainingAgenda: 'x' }), 'a lead edits their own team');
ok(!(await update(T.E1, 'workflows/W1', { memberIds: ['E1', 'E2'] })), 'a member cannot change who is on a to-do');
ok(await update(T.E1, 'workflows/W1', { steps: { 0: { doneBy: { E1: 'now' } } } }, ['steps.`0`.doneBy.E1']), 'a member ticks their own step');

// 13. Daily reports
ok(await update(T.E2, 'daily_reports/2026-12-15', { attendance: { E1: 'present' } }), 'a phone shares the day\'s attendance');
ok(!(await update(T.E2, 'daily_reports/2026-12-15', { postedAt: 'fake' })), 'a phone cannot change the posted report');

// 14. The release notice (app_settings/release)
await db.doc('app_settings/release').set({ latest: '1.5.42', apkUrl: 'https://x/a.apk' });
ok(await read(T.E1, 'app_settings/release'), 'staff read which version is newest');
ok(!(await read(null, 'app_settings/release')), 'a signed-out phone cannot read it');
ok(!(await update(T.E1, 'app_settings/release', { apkUrl: 'https://evil/a.apk' })), 'staff cannot change the download link');
ok(!(await update(T['50'], 'app_settings/release', { latest: '9.9.9' })), 'HR cannot announce a version');

// 15. Changing a saved sale or scheme
const typed = { sheetStatus: 'added', createdBy: 'E1', handledById: 'E3', leadId: '', billNo: '10' };
await db.doc('instant_sales/S1').set({ ...typed, saleValue: 100, photoLinks: [] });
await db.doc('scheme_sales/C1').set({ ...typed, amount: 100 });
for (const [path, field] of [['instant_sales/S1', 'saleValue'], ['scheme_sales/C1', 'amount']]) {
  const what = path.split('/')[0];
  const edit = (n) => ({ [field]: n, billNo: '11', edits: [{ by: 'x', at: 'y', what: 'z' }], sheetOn: { cells: ['10'], heads: [] }, sheetStatus: 'update' });
  ok(!(await update(T.E2, path, edit(1))), `${what}: a colleague who did not add or handle it cannot change it`);
  ok(!(await update(null, path, edit(1))), `${what}: a signed-out phone cannot change it`);
  ok(await update(T.E1, path, edit(2)), `${what}: who added it changes it`);
  ok(await update(T.E3, path, edit(3)), `${what}: who handled it changes it`);
  ok(await update(T.L2, path, edit(4)), `${what}: a lead changes it`);
  ok(!(await update(T.E1, path, { ...edit(5), createdBy: 'E2' })), `${what}: who added it cannot be changed`);
  ok(!(await update(T.E1, path, { ...edit(5), sheetRow: 1 })), `${what}: the sheet row number is the server's`);
  ok(!(await update(T.E1, path, { ...edit(5), sheetStatus: 'added' })), `${what}: a change always goes to the sheet`);
}

// 17. Password requests: HR and the CEO see the queue, staff do not
await db.doc('users/realceo@test.com').set({ empId: 'MN-CEO01', roleType: 'ceo', dept: 'All', collection: ONLINE });
await getAuth().createUser({ email: 'realceo@test.com', password: 'pass1234' });
await db.doc('password_reset_queue/Q1').set({ name: 'E1', status: 'pending' });
const ceo = await signIn('realceo@test.com');
ok(await read(ceo, 'password_reset_queue/Q1'), 'the CEO sees password requests');
ok(await read(T['50'], 'password_reset_queue/Q1'), 'HR sees password requests');
ok(!(await read(T.L2, 'password_reset_queue/Q1')), 'a team lead does not');

// 16. Editing a chat message; deleting to-dos
await db.doc('mn_team_chats/M1').set({ senderId: 'E1', receiverId: 'ALL_HANDS', text: 'old', timestamp: 't', readBy: [] });
await db.doc('mn_team_chats/R1').set({ senderId: 'MN_DAILY_REPORT', receiverId: 'DAILY_REPORTS', text: 'report', timestamp: 't' });
ok(await update(T.E1, 'mn_team_chats/M1', { text: 'new', editedAt: 'now' }), 'the sender edits their message');
ok(!(await update(T.E2, 'mn_team_chats/M1', { text: 'hack', editedAt: 'now' })), 'nobody else edits it');
ok(!(await update(T['50'], 'mn_team_chats/M1', { text: 'hack', editedAt: 'now' })), 'HR cannot edit it either');
ok(!(await update(T.E1, 'mn_team_chats/M1', { text: 'quiet' }, ['text', 'editedAt'])), 'an edit is always marked as edited');
ok(!(await update(T.E1, 'mn_team_chats/M1', { text: 'x', editedAt: 'now', timestamp: 'z' })), 'an edit cannot change the time it was sent');
ok(!(await update(T.E2, 'mn_team_chats/M1', { editedAt: 'later' })), 'nobody else marks it as edited');
ok(await update(T.E2, 'mn_team_chats/M1', { readBy: ['E2'] }), 'reading it still works');
ok(!(await update(T.E1, 'mn_team_chats/R1', { text: 'x', editedAt: 'now' })), 'a daily report cannot be edited');
await db.doc('personal_todos/DUTY-konar-push-2026-12-28-1100').set({ empId: 'E1', title: 'Push' });
await db.doc('personal_todos/TODO-1').set({ empId: 'E1', title: 'Call' });
ok(!(await remove(T.E1, 'personal_todos/DUTY-konar-push-2026-12-28-1100')), 'a scorecard duty cannot be deleted by its owner');
ok(!(await remove(T.L2, 'personal_todos/DUTY-konar-push-2026-12-28-1100')), 'nor by a lead');
ok(!(await remove(T.E2, 'personal_todos/TODO-1')), 'a colleague cannot delete someone\'s to-do');
ok(await remove(T.E1, 'personal_todos/TODO-1'), 'the owner deletes their own to-do');

// 17. Groups the CEO makes: people join only by accepting themselves
const GRP = 'chat_groups/GRP-1';
const newGroup = { id: 'GRP-1', name: 'Diwali', createdBy: 'MN-CEO01', members: ['MN-CEO01'], invited: ['E1', 'E2', 'L1'], declined: [], joinedAt: {} };
ok(!(await create(T['50'], GRP, { ...newGroup, createdBy: '50', members: ['50'] })), 'HR cannot make a group');
ok(!(await create(T.L2, GRP, { ...newGroup, createdBy: 'L2', members: ['L2'] })), 'nor can a team lead');
ok(!(await create(ceo, GRP, { ...newGroup, members: ['MN-CEO01', 'E1'] })), 'the CEO cannot put someone straight in');
ok(await create(ceo, GRP, newGroup), 'the CEO makes a group with invitations');
ok(await read(T.E1, GRP), 'an invited person sees the invitation');
ok(!(await read(T.E3, GRP)), 'others do not see the group');
await db.doc(`${GRP}/messages/GRP-1~M1`).set({ senderId: 'MN-CEO01', receiverId: 'GRP-1', text: 'hello', timestamp: 't', readBy: [] });
ok(!(await read(T.E1, `${GRP}/messages/GRP-1~M1`)), 'an invited person cannot read before accepting');
ok(!(await update(ceo, GRP, { members: ['MN-CEO01', 'E1'], invited: ['E2', 'L1'] })), 'the CEO cannot accept for someone');
ok(!(await update(T.E3, GRP, { members: ['MN-CEO01', 'E3'] })), 'someone not invited cannot join');
ok(!(await update(T.E1, GRP, { members: ['MN-CEO01', 'E1', 'E2'], invited: ['L1'] })), 'nobody accepts for a colleague');
ok(!(await update(T.E1, GRP, { members: ['MN-CEO01', 'E1'], invited: ['E2', 'L1'], name: 'Mine' })), 'accepting changes nothing else');
ok(await update(T.E1, GRP, { members: ['MN-CEO01', 'E1'], invited: ['E2', 'L1'], joinedAt: { E1: 'now' } }), 'an invited person accepts');
ok(await update(T.E2, GRP, { invited: ['L1'], declined: ['E2'] }), 'another declines');
ok(!(await read(T.E2, GRP)), 'and no longer sees the group');
ok(await read(T.E1, `${GRP}/messages/GRP-1~M1`), 'a member reads the messages');
ok(!(await read(T.E2, `${GRP}/messages/GRP-1~M1`)) && !(await read(T.L1, `${GRP}/messages/GRP-1~M1`)) && !(await read(T['50'], `${GRP}/messages/GRP-1~M1`)), 'nobody outside reads them, HR included');
const inGroup = (from) => ({ senderId: from, receiverId: 'GRP-1', text: 'hi', timestamp: 't', readBy: [] });
ok(await create(T.E1, `${GRP}/messages/GRP-1~M2`, inGroup('E1')), 'a member writes');
ok(!(await create(T.E1, `${GRP}/messages/GRP-1~M3`, inGroup('L2'))), 'not in someone else\'s name');
ok(!(await create(T.L1, `${GRP}/messages/GRP-1~M4`, inGroup('L1'))), 'an invited person cannot write yet');
ok(await update(T.E1, `${GRP}/messages/GRP-1~M1`, { readBy: ['E1'] }), 'a member marks it read');
ok(!(await update(T.E1, `${GRP}/messages/GRP-1~M1`, { text: 'hack', editedAt: 'now' })), 'but cannot change its words');
ok(await update(T.E1, `${GRP}/messages/GRP-1~M2`, { text: 'hi all', editedAt: 'now' }), 'the sender edits their own');
/** The same searches the app makes. */
async function search(token, parent, collection, field, op, value) {
  const r = await fetch(`${FS}${parent}:runQuery`, {
    method: 'POST', headers: headers(token),
    body: JSON.stringify({ structuredQuery: {
      from: [{ collectionId: collection }],
      ...(field ? { where: { fieldFilter: { field: { fieldPath: field }, op, value: enc(value) } } } : {}),
    } }),
  });
  const j = await r.json();
  return r.status === 200 ? j.filter((x) => x.document).length : -1;
}
ok((await search(T.E1, '', 'chat_groups', 'members', 'ARRAY_CONTAINS', 'E1')) === 1, 'the app finds my groups');
ok((await search(T.L1, '', 'chat_groups', 'invited', 'ARRAY_CONTAINS', 'L1')) === 1, 'the app finds my invitations');
ok((await search(T.E3, '', 'chat_groups', 'members', 'ARRAY_CONTAINS', 'E3')) === 0, 'an empty search is fine');
ok((await search(T.E3, '', 'chat_groups', 'members', 'ARRAY_CONTAINS', 'E1')) === -1, 'nobody searches for someone else\'s groups');
ok((await search(T.E3, '', 'chat_groups')) === -1, 'nobody lists all groups');
ok((await search(T.E1, `/${GRP}`, 'messages')) === 2, 'a member loads the conversation');
ok((await search(T.E3, `/${GRP}`, 'messages')) === -1, 'others cannot');
ok(await update(ceo, GRP, { invited: ['L1', 'E2', 'E3'], declined: [], name: 'Diwali 2026' }), 'the CEO renames and invites more');
ok(!(await update(T.E1, GRP, { name: 'Mine' })), 'a member cannot rename');
ok(await update(T.E1, GRP, { members: ['MN-CEO01'], declined: ['E1'] }), 'a member leaves');
ok(!(await read(T.E1, `${GRP}/messages/GRP-1~M1`)), 'and can no longer read it');
ok(!(await update(T.E1, GRP, { members: ['MN-CEO01', 'E1'], declined: [] })), 'nor come back without an invitation');
ok(!(await remove(T.E3, GRP)), 'staff cannot delete a group');
ok(await remove(ceo, `${GRP}/messages/GRP-1~M1`) && await remove(ceo, GRP), 'the CEO deletes it with its messages');

// 18. Who is in the Daily Reports group
await db.doc('app_settings/daily_report_people').set({ removed: ['EXT-CC'] });
ok(await update(ceo, 'app_settings/daily_report_people', { removed: [] }), 'the CEO changes the Daily Reports people');
ok(await update(T['50'], 'app_settings/daily_report_people', { removed: ['E1'] }), 'so does HR');
ok(!(await update(T.L2, 'app_settings/daily_report_people', { removed: [] })), 'a team lead does not');
ok(await read(T.E1, 'app_settings/daily_report_people'), 'every phone reads the list');

// 19. Instagram and Meta ads: the online team and the CEO read, nobody writes
await db.doc('meta_insights/2026_12').set({ year: 2026, month: 12 });
ok(await read(ceo, 'meta_insights/2026_12'), 'the CEO reads the Meta figures');
ok(await read(T.E1, 'meta_insights/2026_12'), 'the online team reads them');
ok(!(await read(T.L1, 'meta_insights/2026_12')), 'another department does not see the ad spend');
ok(!(await update(ceo, 'meta_insights/2026_12', { month: 1 })), 'nobody changes them');

// 20. The Meta Analysis page: the CEO and the OTM only
await db.doc('meta_analysis/2026_12').set({ year: 2026, month: 12 });
ok(await read(ceo, 'meta_analysis/2026_12'), 'the CEO reads Meta Analysis');
await db.doc('users/e2@test.com').update({ roleCode: 'OTM' });
ok(await read(T.E2, 'meta_analysis/2026_12'), 'the OTM reads it');
ok(!(await read(T.E1, 'meta_analysis/2026_12')), 'the rest of the online team does not');
ok(!(await read(T['50'], 'meta_analysis/2026_12')), 'nor does HR');
ok(!(await update(ceo, 'meta_analysis/2026_12', { month: 1 })), 'nobody writes it');

console.log(failures ? `${failures} rule check(s) failed` : 'All rule checks passed');
process.exit(failures ? 1 : 0);
