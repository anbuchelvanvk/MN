// Adds another login for the CEO: the email (default admin@mnj.com) signs in
// to the same CEO profile (MN-CEO01) with all of the CEO's rights.
//
// Run it yourself; it needs admin rights on the "mn-family" project and the
// git-ignored tools/service-account.json:
//
//   cd tools
//   node create_ceo_login.mjs [email]
//
// It asks for the password (typing is hidden) and never prints it. Running it
// again for an email that already exists sets that login's password again.

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import admin from 'firebase-admin';

const email = String(process.argv[2] || 'admin@mnj.com').trim().toLowerCase();
if (!email.includes('@')) {
  console.log('Usage: node create_ceo_login.mjs [email]');
  process.exit(1);
}

const here = dirname(fileURLToPath(import.meta.url));
const serviceAccount = JSON.parse(readFileSync(join(here, 'service-account.json'), 'utf8'));
admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });
const db = admin.firestore();

/** Reads a line from the keyboard without showing what is typed. */
function askHidden(question) {
  const CR = String.fromCharCode(13);
  const LF = String.fromCharCode(10);
  const EOT = String.fromCharCode(4);
  const CTRL_C = String.fromCharCode(3);
  const BS = String.fromCharCode(8);
  const DEL = String.fromCharCode(127);
  return new Promise((resolve) => {
    const stdin = process.stdin;
    process.stdout.write(question);
    if (!stdin.isTTY) {
      stdin.setEncoding('utf8');
      stdin.once('data', (d) => resolve(String(d).split(LF)[0].split(CR)[0]));
      return;
    }
    let value = '';
    stdin.setRawMode(true);
    stdin.resume();
    stdin.setEncoding('utf8');
    const onData = (ch) => {
      if (ch === CR || ch === LF || ch === EOT) {
        stdin.setRawMode(false);
        stdin.pause();
        stdin.removeListener('data', onData);
        process.stdout.write(LF);
        resolve(value);
      } else if (ch === CTRL_C) {
        process.stdout.write(LF);
        process.exit(1);
      } else if (ch === BS || ch === DEL) {
        value = value.slice(0, -1);
      } else {
        value += ch;
      }
    };
    stdin.on('data', onData);
  });
}

const ceo = (await db.doc('users/ceoofmn@mnjpark.com').get()).data();
if (!ceo || ceo.empId !== 'MN-CEO01') {
  console.log('The CEO record users/ceoofmn@mnjpark.com was not found; nothing changed.');
  process.exit(1);
}

const password = (await askHidden(`Password for ${email} (hidden): `)).trim();
if (password.length < 6) {
  console.log('The password must be at least 6 characters; nothing changed.');
  process.exit(1);
}

// 1. The login itself.
let user;
try {
  user = await admin.auth().getUserByEmail(email);
  await admin.auth().updateUser(user.uid, { password, disabled: false });
  console.log(`Login ${email} already existed: password set again.`);
} catch (e) {
  if (e.code !== 'auth/user-not-found') throw e;
  user = await admin.auth().createUser({ email, password, emailVerified: true, displayName: ceo.name || 'CEO' });
  console.log(`Login ${email} created.`);
}

// 2. users/{email}: points the login at the CEO's profile, so the app and
//    the security rules treat it as the CEO.
const keep = ['empId', 'role', 'roleType', 'collection', 'dept', 'name', 'initials'];
await db.doc(`users/${email}`).set({
  ...Object.fromEntries(keep.filter((k) => ceo[k] !== undefined).map((k) => [k, ceo[k]])),
  email,
  loginFor: 'MN-CEO01',
  createdAt: admin.firestore.FieldValue.serverTimestamp(),
});
console.log(`users/${email} -> MN-CEO01 (${ceo.roleType}). Done: sign in with ${email}.`);
process.exit(0);
