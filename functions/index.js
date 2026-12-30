// MN Family — password reset verified by HR or the CEO.
//
// Flow
//   1. Staff member (signed out) taps "Forgot password" and enters their email.
//      requestPasswordReset creates a request and returns a 5-character code
//      plus a private resume token to that phone only.
//   2. They tell the code to HR or the CEO in person / on a call.
//   3. HR (or the CEO) opens "Password requests" in the app and types the code
//      against that person: hrVerifyPasswordReset approves the request.
//   4. The staff member's phone sees the approval (getPasswordResetStatus) and
//      shows a "set new password" form: completePasswordReset sets it.
//
// The code and token are stored only as SHA-256 hashes in password_resets/,
// which clients can never read (see firestore.rules). HR sees only the
// password_reset_queue/ summary (who asked, when, status) — never the code.

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { setGlobalOptions } = require('firebase-functions/v2');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');
const crypto = require('crypto');

initializeApp();
// At most 2 copies of each function: plenty for the team (each copy serves
// many requests at once), and it keeps the project inside Cloud Run's CPU
// quota for the region (at 5 each, updates were refused for lack of CPU).
setGlobalOptions({ region: 'asia-south1', maxInstances: 2 });

const db = getFirestore();
// Leadership logins that HR / CEO can never switch off. Roles themselves
// come only from users/{email} (see callerRole), never from the address.
const LEADERSHIP = { 'ceoofmn@mnjpark.com': 'ceo', 'hr@mnj.com': 'hr' };
// Password-reset requests allowed across all staff in 10 minutes.
const RESET_WINDOW_MS = 10 * 60 * 1000;
const RESET_WINDOW_MAX = 30;
const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no 0/O, 1/I
const CODE_TTL_MS = 30 * 60 * 1000; // code valid 30 minutes
const APPROVAL_TTL_MS = 20 * 60 * 1000; // after approval, 20 minutes to set it
const MAX_ATTEMPTS = 5;

const sha = (s) => crypto.createHash('sha256').update(String(s)).digest('hex');
const now = () => Date.now();

function newCode() {
  const bytes = crypto.randomBytes(5);
  let out = '';
  for (let i = 0; i < 5; i++) out += CODE_ALPHABET[bytes[i] % CODE_ALPHABET.length];
  return out;
}

function cleanEmail(v) {
  return String(v || '').trim().toLowerCase();
}

async function callerRole(auth) {
  if (!auth || !auth.token || !auth.token.email) return null;
  const email = cleanEmail(auth.token.email);
  // The role is what HR / the CEO saved on users/{email}. A matching email
  // alone is not trusted: if a leadership account were ever deleted,
  // whoever registered the address again must not become CEO or HR.
  const snap = await db.collection('users').doc(email).get();
  return snap.exists ? String(snap.get('roleType') || 'employee').toLowerCase() : null;
}

/** Step 1: staff member asks for a reset. No sign-in needed. */
exports.requestPasswordReset = onCall(async (req) => {
  const email = cleanEmail(req.data && req.data.email);
  if (!email || !email.includes('@')) {
    throw new HttpsError('invalid-argument', 'Enter your official email address.');
  }
  // Too many requests across all staff in a short time: someone is
  // trying addresses. Slow them down.
  const lately = await db.collection('password_resets')
    .where('createdAt', '>', now() - RESET_WINDOW_MS).count().get();
  if (lately.data().count >= RESET_WINDOW_MAX) {
    throw new HttpsError('resource-exhausted', 'Too many reset requests right now. Please try again in a few minutes.');
  }

  const userDoc = await db.collection('users').doc(email).get();
  if (!userDoc.exists) {
    // Answer exactly as for a real staff email, so this cannot be used to
    // find out which addresses are staff logins. The request never reaches
    // HR's queue, so it can never be approved; it simply expires.
    const ref = db.collection('password_resets').doc();
    const createdAt = now();
    const expiresAt = createdAt + CODE_TTL_MS;
    const code = newCode();
    const token = crypto.randomBytes(24).toString('hex');
    await ref.set({
      email,
      decoy: true,
      codeHash: sha(`${ref.id}:${code}`),
      tokenHash: sha(token),
      status: 'pending',
      attempts: 0,
      createdAt,
      expiresAt,
    });
    return { requestId: ref.id, code, token, expiresAt, name: email.split('@')[0] };
  }

  // One live request per person: cancel older pending ones.
  const open = await db
    .collection('password_resets')
    .where('email', '==', email)
    .where('status', 'in', ['pending', 'approved'])
    .get();
  const recent = open.docs.find((d) => now() - (d.get('createdAt') || 0) < 60 * 1000);
  if (recent) {
    throw new HttpsError('resource-exhausted', 'A code was just created. Please wait a minute before asking again.');
  }
  const batch = db.batch();
  open.docs.forEach((d) => {
    batch.update(d.ref, { status: 'cancelled' });
    batch.set(db.collection('password_reset_queue').doc(d.id), { status: 'cancelled' }, { merge: true });
  });

  const code = newCode();
  const token = crypto.randomBytes(24).toString('hex');
  const ref = db.collection('password_resets').doc();
  const createdAt = now();
  const expiresAt = createdAt + CODE_TTL_MS;
  const name = String(userDoc.get('name') || userDoc.get('displayName') || email.split('@')[0]);
  const empId = String(userDoc.get('empId') || '');

  batch.set(ref, {
    email,
    empId,
    name,
    codeHash: sha(`${ref.id}:${code}`),
    tokenHash: sha(token),
    status: 'pending',
    attempts: 0,
    createdAt,
    expiresAt,
  });
  batch.set(db.collection('password_reset_queue').doc(ref.id), {
    email,
    empId,
    name,
    status: 'pending',
    createdAt,
    expiresAt,
  });
  await batch.commit();

  return { requestId: ref.id, code, token, expiresAt, name };
});

/** Step 3: HR / CEO types the code the staff member read out. */
exports.hrVerifyPasswordReset = onCall(async (req) => {
  const role = await callerRole(req.auth);
  if (role !== 'hr' && role !== 'ceo') {
    throw new HttpsError('permission-denied', 'Only HR or the CEO can approve password resets.');
  }
  const requestId = String((req.data && req.data.requestId) || '');
  const code = String((req.data && req.data.code) || '').trim().toUpperCase();
  if (!requestId || code.length !== 5) {
    throw new HttpsError('invalid-argument', 'Enter the 5-character code.');
  }

  const ref = db.collection('password_resets').doc(requestId);
  const queueRef = db.collection('password_reset_queue').doc(requestId);
  const approver = cleanEmail(req.auth.token.email);

  // Errors are returned from the transaction (not thrown inside it) so the
  // attempt counter / expiry status are actually committed.
  const result = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) return { err: ['not-found', 'This request no longer exists.'] };
    const r = snap.data();
    if (r.decoy === true) return { err: ['not-found', 'This request no longer exists.'] };
    if (r.status !== 'pending') {
      return { err: ['failed-precondition', `This request is already ${r.status}.`] };
    }
    if (now() > r.expiresAt) {
      tx.update(ref, { status: 'expired' });
      tx.set(queueRef, { status: 'expired' }, { merge: true });
      return { err: ['deadline-exceeded', 'This code has expired. Ask them to request a new one.'] };
    }
    if (sha(`${requestId}:${code}`) !== r.codeHash) {
      const attempts = (r.attempts || 0) + 1;
      const locked = attempts >= MAX_ATTEMPTS;
      tx.update(ref, { attempts, ...(locked ? { status: 'locked' } : {}) });
      if (locked) tx.set(queueRef, { status: 'locked' }, { merge: true });
      return {
        err: [
          'permission-denied',
          locked
            ? 'Too many wrong codes. This request is locked; ask them to start again.'
            : `That code does not match. ${MAX_ATTEMPTS - attempts} tries left.`,
        ],
      };
    }
    const approvedAt = now();
    const update = { status: 'approved', approvedBy: approver, approvedAt, expiresAt: approvedAt + APPROVAL_TTL_MS };
    tx.update(ref, update);
    tx.set(queueRef, update, { merge: true });
    return { ok: true, name: r.name, email: r.email };
  });
  if (result.err) throw new HttpsError(result.err[0], result.err[1]);
  return result;
});

async function loadOwnRequest(data) {
  const requestId = String((data && data.requestId) || '');
  const token = String((data && data.token) || '');
  if (!requestId || !token) throw new HttpsError('invalid-argument', 'Missing request details.');
  const ref = db.collection('password_resets').doc(requestId);
  const snap = await ref.get();
  if (!snap.exists || snap.get('tokenHash') !== sha(token)) {
    throw new HttpsError('not-found', 'This reset request was not found. Please start again.');
  }
  return { ref, r: snap.data(), requestId };
}

/** Step 4a: the staff member's phone checks whether HR has approved. */
exports.getPasswordResetStatus = onCall(async (req) => {
  const { ref, r, requestId } = await loadOwnRequest(req.data);
  let status = r.status;
  if ((status === 'pending' || status === 'approved') && now() > r.expiresAt) {
    status = 'expired';
    await ref.update({ status });
    await db.collection('password_reset_queue').doc(requestId).set({ status }, { merge: true });
  }
  return { status, expiresAt: r.expiresAt, approvedBy: r.approvedBy || null };
});

/** Step 4b: after approval, set the new password. */
exports.completePasswordReset = onCall(async (req) => {
  const { ref, r, requestId } = await loadOwnRequest(req.data);
  const password = String((req.data && req.data.newPassword) || '');
  if (r.decoy === true || r.status !== 'approved') {
    throw new HttpsError('failed-precondition', 'HR or the CEO has not approved this request yet.');
  }
  if (now() > r.expiresAt) {
    await ref.update({ status: 'expired' });
    throw new HttpsError('deadline-exceeded', 'The approval has expired. Please start again.');
  }
  if (password.length < 6) {
    throw new HttpsError('invalid-argument', 'Password must be at least 6 characters.');
  }

  let user;
  try {
    user = await getAuth().getUserByEmail(r.email);
  } catch (e) {
    throw new HttpsError('not-found', 'No login exists for this email yet. Ask HR to create it.');
  }
  await getAuth().updateUser(user.uid, { password });
  // Sign the account out everywhere else.
  await getAuth().revokeRefreshTokens(user.uid);

  const done = { status: 'completed', completedAt: now() };
  await ref.update(done);
  await db.collection('password_reset_queue').doc(requestId).set(done, { merge: true });
  return { ok: true, email: r.email };
});

// The app's public web API key (the same one inside the app, in
// lib/firebase_options.dart): used only to check a password below.
const WEB_API_KEY = process.env.WEB_API_KEY || 'AIzaSyAPgk_EG0XcF0oh2WAv2ygB8gpSN5D6uQw';

/**
 * Sign-in with a staff number (e.g. "65" or "MN-TL1002"): gives that
 * person's login email back, but only to someone who also typed that
 * person's correct password. Without the password nothing is revealed, so
 * this cannot be used to collect staff emails. (Looking the number up on
 * the phone before sign-in failed: the security rules rightly refuse reads
 * to signed-out phones.)
 */
// Wrong-password limits for sign-in by staff number. Every attempt reaches
// Google from this server, so Google's own "too many attempts" guard sees one
// address for all staff: without these, one person guessing could get every
// staff-number sign-in blocked, or keep guessing one person's password.
const LOGIN_WINDOW_MS = 15 * 60 * 1000;
const LOGIN_MAX_PER_ID = 8; // wrong tries on one staff number per 15 minutes
const LOGIN_MAX_PER_IP = 40; // wrong tries from one internet address per 15 minutes
const throttleRef = (kind, key) => db.collection('login_throttle').doc(`${kind}_${sha(key).slice(0, 32)}`);
async function failsSoFar(ref) {
  const d = (await ref.get()).data();
  return d && Date.now() - d.start < LOGIN_WINDOW_MS ? d.fails : 0;
}
async function noteFailure(ref) {
  await db.runTransaction(async (tx) => {
    const d = (await tx.get(ref)).data();
    if (!d || Date.now() - d.start >= LOGIN_WINDOW_MS) tx.set(ref, { start: Date.now(), fails: 1 });
    else tx.update(ref, { fails: d.fails + 1 });
  });
}
function callerAddress(req) {
  const fwd = String(req.rawRequest?.headers?.['x-forwarded-for'] || '').split(',')[0].trim();
  return fwd || req.rawRequest?.ip || 'unknown';
}

exports.emailForStaffId = onCall(async (req) => {
  const refuse = () => new HttpsError('permission-denied', 'Email / Password incorrect');
  const id = String((req.data && req.data.id) || '').trim();
  const password = String((req.data && req.data.password) || '');
  if (!id || id.length > 40 || !password) throw refuse();
  const idRef = throttleRef('id', id.toUpperCase());
  const ipRef = throttleRef('ip', callerAddress(req));
  if ((await failsSoFar(idRef)) >= LOGIN_MAX_PER_ID || (await failsSoFar(ipRef)) >= LOGIN_MAX_PER_IP) {
    throw new HttpsError('resource-exhausted', 'too-many-requests');
  }
  const failed = async () => {
    await Promise.all([noteFailure(idRef), noteFailure(ipRef)]).catch(() => {});
    return refuse();
  };
  let snap = await db.collection('users').where('empId', '==', id).limit(2).get();
  if (snap.empty && id.toUpperCase() !== id) {
    snap = await db.collection('users').where('empId', '==', id.toUpperCase()).limit(2).get();
  }
  if (snap.size !== 1) throw await failed();
  const email = snap.docs[0].id;
  const host = process.env.FIREBASE_AUTH_EMULATOR_HOST;
  const base = host ? `http://${host}/identitytoolkit.googleapis.com/v1` : 'https://identitytoolkit.googleapis.com/v1';
  let res;
  try {
    res = await fetch(`${base}/accounts:signInWithPassword?key=${WEB_API_KEY}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password, returnSecureToken: false }),
    });
  } catch (e) {
    throw new HttpsError('unavailable', 'Login service unavailable. Please check your connection and try again.');
  }
  if (!res.ok) {
    const body = await res.json().catch(() => ({}));
    const code = String(body?.error?.message || '');
    if (code.startsWith('USER_DISABLED')) throw new HttpsError('permission-denied', 'user-disabled');
    if (code.startsWith('TOO_MANY_ATTEMPTS')) throw new HttpsError('resource-exhausted', 'too-many-requests');
    throw await failed();
  }
  await idRef.delete().catch(() => {}); // right password: start this staff number afresh
  return { email };
});

// Company data backup / delete / restore (CEO only)
/**
 * Relieving a staff member: switch their Firebase sign-in off and sign them
 * out of every phone. HR or CEO only; leadership accounts cannot be switched off.
 */
exports.disableStaffLogin = onCall(async (req) => {
  const role = await callerRole(req.auth);
  if (role !== 'hr' && role !== 'ceo') {
    throw new HttpsError('permission-denied', 'Only HR or the CEO can do this.');
  }
  const email = cleanEmail(req.data && req.data.email);
  if (!email || !email.includes('@')) {
    throw new HttpsError('invalid-argument', 'Missing email.');
  }
  if (LEADERSHIP[email]) {
    throw new HttpsError('failed-precondition', 'Leadership accounts cannot be switched off.');
  }
  let user;
  try {
    user = await getAuth().getUserByEmail(email);
  } catch (e) {
    if (e && e.code === 'auth/user-not-found') return { ok: true, note: 'no sign-in account' };
    throw e;
  }
  await getAuth().updateUser(user.uid, { disabled: true });
  await getAuth().revokeRefreshTokens(user.uid);
  // Stop push notifications to their phone(s) at once (group chats and the
  // 9 PM reports would otherwise keep arriving on a relieved person's phone).
  try {
    const u = await db.collection('users').doc(email).get();
    const empId = u.exists ? String(u.get('empId') || '').trim() : '';
    if (empId) {
      await db.collection('push_tokens').doc(empId).delete();
      // ... and out of the CEO's chat groups.
      for (const field of ['members', 'invited']) {
        const groups = await db.collection('chat_groups').where(field, 'array-contains', empId).get();
        for (const g of groups.docs) {
          await g.ref.update({ members: FieldValue.arrayRemove(empId), invited: FieldValue.arrayRemove(empId) });
        }
      }
    }
  } catch (e) {
    console.log('push token cleanup note', e.message);
  }
  await db.collection('relieved_staff').doc(email).set({
    email,
    disabledBy: cleanEmail(req.auth.token.email),
    disabledAt: new Date(),
  });
  return { ok: true };
});

/**
 * Rejoining: a relieved staff member hired again gets their sign-in back
 * on, with the password HR typed in the hire form (when given). HR or CEO
 * only, and only for a login that was switched off by relieving (an active
 * login is never changed here, so this cannot reset anyone's password).
 */
exports.enableStaffLogin = onCall(async (req) => {
  const role = await callerRole(req.auth);
  if (role !== 'hr' && role !== 'ceo') {
    throw new HttpsError('permission-denied', 'Only HR or the CEO can do this.');
  }
  const email = cleanEmail(req.data && req.data.email);
  if (!email || !email.includes('@')) {
    throw new HttpsError('invalid-argument', 'Missing email.');
  }
  const password = String((req.data && req.data.password) || '');
  // They must be back on the staff list (the hire saved users/{email}).
  const userDoc = await db.collection('users').doc(email).get();
  if (!userDoc.exists) {
    throw new HttpsError('failed-precondition', 'Add them as staff first.');
  }
  let user;
  try {
    user = await getAuth().getUserByEmail(email);
  } catch (e) {
    if (e && e.code === 'auth/user-not-found') return { ok: true, note: 'no sign-in account' };
    throw e;
  }
  const relievedRef = db.collection('relieved_staff').doc(email);
  const relieved = await relievedRef.get();
  if (!user.disabled && !relieved.exists) return { ok: true, note: 'already active' };
  await getAuth().updateUser(user.uid, {
    disabled: false,
    ...(password.length >= 6 ? { password } : {}),
  });
  await relievedRef.delete();
  return { ok: true, enabled: true, passwordSet: password.length >= 6 };
});

/**
 * A new staff member's sign-in, made by the server (HR or CEO only) with the
 * password HR typed in the hire form. The app used to make it from HR's phone
 * through public sign-up; with this, public sign-up can be switched off in
 * the Firebase Console. Never changes an existing login (so it cannot be used
 * to reset someone's password): a rejoining person goes through
 * enableStaffLogin.
 */
exports.createStaffLogin = onCall(async (req) => {
  const role = await callerRole(req.auth);
  if (role !== 'hr' && role !== 'ceo') {
    throw new HttpsError('permission-denied', 'Only HR or the CEO can do this.');
  }
  const email = cleanEmail(req.data && req.data.email);
  if (!email || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
    throw new HttpsError('invalid-argument', 'Missing or wrong email.');
  }
  const password = String((req.data && req.data.password) || '');
  if (password.length < 6) {
    throw new HttpsError('invalid-argument', 'The password needs at least 6 characters.');
  }
  // Only for someone already on the staff list (the hire saved users/{email}).
  const userDoc = await db.collection('users').doc(email).get();
  if (!userDoc.exists) {
    throw new HttpsError('failed-precondition', 'Add them as staff first.');
  }
  try {
    await getAuth().getUserByEmail(email);
    return { ok: true, note: 'already has a login' };
  } catch (e) {
    if (!e || e.code !== 'auth/user-not-found') throw e;
  }
  await getAuth().createUser({ email, password, displayName: String(userDoc.get('name') || '') || undefined });
  return { ok: true, created: true };
});

Object.assign(exports, require('./data_vault'));

// Push notifications for notices and chat (see push.js).
Object.assign(exports, require('./push'));

// Automatic 9 PM "Daily Report / To-Do Updates" group (see daily_report.js).
const dailyReport = require('./daily_report');
exports.dailyReport9pm = dailyReport.dailyReport9pm;
exports.postDailyReportsNow = dailyReport.postDailyReportsNow;

// Konar reminders: late steps, shoot days, follow-ups, designs, AC report.
exports.konarNudges = require('./konar_nudges').konarNudges;

// Reminder pushes: a push to the owner when a reminder's time comes.
exports.reminderPush = require('./reminders').reminderPush;

// Blocker tickets: one notice when a ticket passes its due time unsolved.
exports.blockerOverdue = require('./blockers').blockerOverdue;

// Instant Sale: each sale saved in the app is added to the Team Score sheet.
exports.instantSaleToSheet = require('./instant_sales').instantSaleToSheet;
exports.schemeSaleToSheet = require('./instant_sales').schemeSaleToSheet;

// Sales, schemes and converted leads recorded in the daily and monthly scorecards.
const scorecardSales = require('./scorecard_sales');
exports.scorecardOnSale = scorecardSales.scorecardOnSale;
exports.scorecardOnScheme = scorecardSales.scorecardOnScheme;
exports.scorecardOnLead = scorecardSales.scorecardOnLead;
exports.scorecardOnWorkflow = scorecardSales.scorecardOnWorkflow;
exports.scorecardOnDuty = scorecardSales.scorecardOnDuty;
exports.scorecardOnDay = scorecardSales.scorecardOnDay;

// Instagram and Meta ads, beside the team's numbers on the monthly scorecard.
exports.metaInsights = require('./meta_insights').metaInsights;
exports.refreshMetaAnalysis = require('./meta_insights').refreshMetaAnalysis;

// Instant Sale bill and product photos to the team's Drive folder.
exports.salePhotosToDrive = require('./sale_photos').salePhotosToDrive;

// Purchase Department parcel photos and unboxing videos to its Drive folder.
exports.purchasePhotosToDrive = require('./purchase_media').purchasePhotosToDrive;
exports.purchaseVideoSession = require('./purchase_media').purchaseVideoSession;

// Daily IBJA gold / silver / platinum rates for purchase bills.
// KONAR Book PDFs and media drafts: the phone gets a one-file Drive upload.
exports.driveUploadSession = require('./drive_uploads').driveUploadSession;
exports.driveUploadShare = require('./drive_uploads').driveUploadShare;

exports.metalRatesDaily = require('./metal_rates').metalRatesDaily;
exports.refreshMetalRates = require('./metal_rates').refreshMetalRates;
