// Local check of sign-in by staff number (emailForStaffId) and of who may
// open a Drive upload (driveUploadSession / driveUploadShare), against the
// Firebase emulators only. Run with:
//   firebase emulators:exec --only auth,firestore,functions --project demo-mnfamily "node functions/emulator_login_drive_test.mjs"
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');

const PROJECT = process.env.GCLOUD_PROJECT || 'demo-mnfamily';
const FN = `http://127.0.0.1:5001/${PROJECT}/asia-south1`;
const AUTH = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
process.env.FIRESTORE_EMULATOR_HOST ||= '127.0.0.1:8080';
process.env.FIREBASE_AUTH_EMULATOR_HOST ||= '127.0.0.1:9099';
if (!PROJECT.startsWith('demo-')) throw new Error('Use a demo- project id with the emulators');
initializeApp({ projectId: PROJECT });
const db = getFirestore();

let failures = 0;
const ok = (cond, msg) => { console.log(`${cond ? 'PASS' : 'FAIL'}  ${msg}`); if (!cond) failures++; };

async function call(name, data, idToken) {
  const r = await fetch(`${FN}/${name}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(idToken ? { Authorization: `Bearer ${idToken}` } : {}) },
    body: JSON.stringify({ data }),
  });
  const j = await r.json();
  return j.error ? { error: j.error } : j.result;
}
async function signIn(email, password) {
  const r = await fetch(`${AUTH}/accounts:signInWithPassword?key=fake`, {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  return r.json();
}

await db.doc('users/staff@test.com').set({ empId: '65', roleType: 'employee', name: 'Staff' });
await db.doc('users/lead@test.com').set({ empId: 'MN-TL2001', roleType: 'team_lead', name: 'Lead' });
await getAuth().createUser({ email: 'staff@test.com', password: 'staffpass1' });
await getAuth().createUser({ email: 'lead@test.com', password: 'leadpass1' });
await getAuth().createUser({ email: 'outsider@test.com', password: 'outpass1' });
const staffToken = (await signIn('staff@test.com', 'staffpass1')).idToken;
const leadToken = (await signIn('lead@test.com', 'leadpass1')).idToken;
const outsiderToken = (await signIn('outsider@test.com', 'outpass1')).idToken;

// --- Sign-in by staff number ---
const good = await call('emailForStaffId', { id: '65', password: 'staffpass1' });
ok(good.email === 'staff@test.com', 'staff number + right password gives the login email');
const lower = await call('emailForStaffId', { id: 'mn-tl2001', password: 'leadpass1' });
ok(lower.email === 'lead@test.com', 'staff number typed in small letters still works');
const wrong = await call('emailForStaffId', { id: '65', password: 'nope' });
ok(wrong.error?.status === 'PERMISSION_DENIED' && !JSON.stringify(wrong).includes('staff@test.com'),
  'wrong password reveals no email');
const unknown = await call('emailForStaffId', { id: '9999', password: 'staffpass1' });
ok(unknown.error?.status === 'PERMISSION_DENIED', 'unknown staff number refused the same way');
const empty = await call('emailForStaffId', { id: '65' });
ok(empty.error?.status === 'PERMISSION_DENIED', 'no password refused');

// Guessing limit: 8 wrong passwords on one staff number, then even the right
// one waits; other staff numbers are not affected.
await db.doc('users/guess@test.com').set({ empId: '77', roleType: 'employee', name: 'Guess' });
await getAuth().createUser({ email: 'guess@test.com', password: 'guesspass1' });
for (let i = 0; i < 8; i++) await call('emailForStaffId', { id: '77', password: `wrong${i}` });
const blocked = await call('emailForStaffId', { id: '77', password: 'guesspass1' });
ok(blocked.error?.status === 'RESOURCE_EXHAUSTED', 'after 8 wrong passwords a staff number waits 15 minutes');
ok((await call('emailForStaffId', { id: '65', password: 'staffpass1' })).email === 'staff@test.com',
  'another staff number still signs in');
await db.collection('login_throttle').get().then((s) => Promise.all(s.docs.map((d) => d.ref.delete())));
ok((await call('emailForStaffId', { id: '77', password: 'guesspass1' })).email === 'guess@test.com',
  'after the wait the right password works again');

// --- Drive upload session (the Drive web app is not set up here, so an
// allowed caller gets FAILED_PRECONDITION: past every check) ---
const pdf = { purpose: 'konar_book', name: 'Book.pdf', mime: 'application/pdf', size: 1000 };
ok((await call('driveUploadSession', pdf)).error?.status === 'UNAUTHENTICATED', 'signed out: refused');
ok((await call('driveUploadSession', pdf, outsiderToken)).error?.status === 'PERMISSION_DENIED',
  'account without a staff record: refused');
ok((await call('driveUploadSession', pdf, staffToken)).error?.status === 'PERMISSION_DENIED',
  'staff cannot upload a KONAR Book');
ok((await call('driveUploadSession', pdf, leadToken)).error?.status === 'FAILED_PRECONDITION',
  'a lead passes the checks for a KONAR Book');
ok((await call('driveUploadSession', { ...pdf, mime: 'text/html' }, leadToken)).error?.status === 'INVALID_ARGUMENT',
  'a KONAR Book must be a PDF');
ok((await call('driveUploadSession', { ...pdf, purpose: 'anything' }, leadToken)).error?.status === 'INVALID_ARGUMENT',
  'unknown upload kind refused');
const media = { purpose: 'media', name: 'draft.mp4', mime: 'video/mp4', size: 5000 };
ok((await call('driveUploadSession', media, staffToken)).error?.status === 'FAILED_PRECONDITION',
  'staff pass the checks for a media draft');
ok((await call('driveUploadSession', { ...media, size: 0 }, staffToken)).error?.status === 'INVALID_ARGUMENT',
  'empty file refused');
ok((await call('driveUploadSession', { ...media, folderId: 'someone-elses-folder' }, staffToken)).error?.status === 'FAILED_PRECONDITION',
  'a folder sent by the phone is ignored (the server picks it)');
ok((await call('driveUploadShare', { purpose: 'konar_book', fileId: 'abcdefghijkl' }, staffToken)).error?.status === 'PERMISSION_DENIED',
  'staff cannot share a KONAR Book file');
ok((await call('driveUploadShare', { purpose: 'media', fileId: '../x' }, staffToken)).error?.status === 'INVALID_ARGUMENT',
  'share needs a real Drive file ID');

// --- New staff login, made by the server (HR / CEO only) ---
await db.doc('users/hr@test.com').set({ empId: '50', roleType: 'hr', name: 'HR' });
await getAuth().createUser({ email: 'hr@test.com', password: 'hrpass12' });
const hrToken = (await signIn('hr@test.com', 'hrpass12')).idToken;
await db.doc('users/newhire@test.com').set({ empId: '80', roleType: 'employee', name: 'New Hire' });
const make = { email: 'newhire@test.com', password: 'welcome1' };
ok(['UNAUTHENTICATED', 'PERMISSION_DENIED'].includes((await call('createStaffLogin', make)).error?.status), 'new login: signed out refused');
ok((await call('createStaffLogin', make, staffToken)).error?.status === 'PERMISSION_DENIED', 'new login: staff refused');
ok((await call('createStaffLogin', make, leadToken)).error?.status === 'PERMISSION_DENIED', 'new login: lead refused');
ok((await call('createStaffLogin', { email: 'notstaff@test.com', password: 'welcome1' }, hrToken)).error?.status === 'FAILED_PRECONDITION',
  'new login: only for someone on the staff list');
ok((await call('createStaffLogin', { ...make, password: '123' }, hrToken)).error?.status === 'INVALID_ARGUMENT', 'new login: short password refused');
const made = await call('createStaffLogin', make, hrToken);
ok(made.created === true, 'HR makes the new login');
ok(!!(await signIn('newhire@test.com', 'welcome1')).idToken, 'the new person can sign in');
const again = await call('createStaffLogin', { ...make, password: 'changed99' }, hrToken);
ok(again.note === 'already has a login' && !!(await signIn('newhire@test.com', 'welcome1')).idToken,
  'an existing login is never changed (no password reset through this)');

console.log(failures ? `${failures} FAILED` : 'ALL PASSED');
process.exit(failures ? 1 : 0);
