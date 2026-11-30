// Moves one staff login to a new email (and optionally sets a new password).
//
// Run it yourself; it needs admin rights on the "mn-family" project and the
// git-ignored tools/service-account.json.
//
//   cd tools
//   node change_staff_email.mjs <old email> <new email> [new name]
//
// It then asks for the new password (typing is hidden; press Enter to keep
// the current one). It never prints the password. (A line
// "<new email>,<new password>" in the git-ignored tools/staff_passwords.csv
// is used instead, if you have that file.)
//
// What it does:
//   1. Firebase Auth: changes the login email (the person keeps the same
//      account, history and data) and, if given, the password; signs the
//      account out everywhere so the old login stops working.
//   2. users/{email}: copies the staff record to the new email and removes
//      the old one (sign-in looks people up by email).
//   3. Every *_employees collection: updates the email (and name) on the
//      employee record.

import { readFileSync, existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import admin from 'firebase-admin';

const [, , oldArg, newArg, ...nameParts] = process.argv;
const oldEmail = String(oldArg || '').trim().toLowerCase();
const newEmail = String(newArg || '').trim().toLowerCase();
const newName = nameParts.join(' ').trim();
if (!oldEmail.includes('@') || !newEmail.includes('@')) {
  console.log('Usage: node change_staff_email.mjs <old email> <new email> [new name]');
  process.exit(1);
}

const here = dirname(fileURLToPath(import.meta.url));
const serviceAccount = JSON.parse(readFileSync(join(here, 'service-account.json'), 'utf8'));
admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });
const db = admin.firestore();

let password = '';
const csv = join(here, 'staff_passwords.csv');
if (existsSync(csv)) {
  for (const line of readFileSync(csv, 'utf8').split(/\r?\n/)) {
    const i = line.indexOf(',');
    if (i > 0 && line.slice(0, i).trim().toLowerCase() === newEmail) password = line.slice(i + 1).trim();
  }
}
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

if (!password) {
  password = (await askHidden(`New password for ${newEmail} (hidden; Enter to keep the current one): `)).trim();
}
if (password && password.length < 6) {
  console.log('The password must be at least 6 characters.');
  process.exit(1);
}

// 1. Firebase Auth
let user;
try {
  user = await admin.auth().getUserByEmail(oldEmail);
} catch {
  try {
    user = await admin.auth().getUserByEmail(newEmail);
    console.log(`Auth: ${oldEmail} not found, ${newEmail} already exists - updating it.`);
  } catch {
    user = null;
  }
}
if (user) {
  await admin.auth().updateUser(user.uid, {
    email: newEmail,
    ...(newName ? { displayName: newName } : {}),
    ...(password ? { password } : {}),
  });
  await admin.auth().revokeRefreshTokens(user.uid);
  console.log(`Auth: login is now ${newEmail}${password ? ' with the new password' : ''}.`);
} else if (password) {
  user = await admin.auth().createUser({ email: newEmail, password, ...(newName ? { displayName: newName } : {}) });
  console.log(`Auth: created a login for ${newEmail}.`);
} else {
  console.log(`Auth: no login for ${oldEmail}; add "${newEmail},<password>" to staff_passwords.csv to create one.`);
}

// 2. users/{email}
const oldUser = await db.collection('users').doc(oldEmail).get();
if (oldUser.exists) {
  await db.collection('users').doc(newEmail).set(
    { ...oldUser.data(), email: newEmail, ...(newName ? { name: newName } : {}) },
    { merge: true },
  );
  await oldUser.ref.delete();
  console.log(`users: moved ${oldEmail} -> ${newEmail}.`);
} else {
  console.log(`users: no record under ${oldEmail} (nothing to move).`);
}

// 3. employee records
let changed = 0;
for (const col of await db.listCollections()) {
  if (!col.id.endsWith('_employees')) continue;
  const snap = await col.where('email', '==', oldEmail).get();
  for (const d of snap.docs) {
    await d.ref.update({ email: newEmail, ...(newName ? { name: newName, initials: newName.slice(0, 2).toUpperCase() } : {}) });
    changed++;
    console.log(`${col.id}/${d.id}: email updated.`);
  }
}
if (!changed) console.log('Employee records: none had the old email.');
console.log('Done.');
process.exit(0);
