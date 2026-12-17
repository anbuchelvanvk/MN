// KONAR Book PDFs and Creative Media drafts -> their Drive folders.
//
// The phone never holds the Drive web app's secret. It asks
// driveUploadSession for a one-file Drive upload (the server checks who is
// asking and picks the folder), then sends the file straight to Drive -
// the same way as a parcel's unboxing video (purchase_media.js).
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { getFirestore } = require('firebase-admin/firestore');

// The folders live here, on the server: a phone cannot choose another one.
const PURPOSES = {
  konar_book: {
    folderId: '125XQXutoTwVnedJBf03qenUXn88BniCx',
    mimes: /^application\/pdf$/,
    maxBytes: 200 * 1024 * 1024,
    // Same people as the konar_books rule: HR, the CEO and leads.
    allowed: (u) => ['ceo', 'hr', 'team_lead', 'dept_head'].includes(String(u.roleType || '').toLowerCase())
      || String(u.roleCode || '').toUpperCase() === 'OTM',
    refusal: 'Only HR, the CEO or a team lead uploads a KONAR Book.',
  },
  media: {
    folderId: '1zfY6b6xuI8GOT1cfUOw3DpXa2u81-BX2',
    mimes: /^(image|video)\/[\w.+-]+$|^application\/(pdf|octet-stream)$/,
    maxBytes: 2 * 1024 * 1024 * 1024,
    allowed: () => true, // any staff member submits drafts for review
    refusal: '',
  },
};

async function driveConfig(db) {
  const snap = await db.collection('server_config').doc('drive').get();
  const cfg = snap.exists ? snap.data() : null;
  if (!cfg || !cfg.url || !cfg.secret) throw new Error('The Drive folder upload is not set up yet.');
  return cfg;
}

function cleanName(v) {
  const name = String(v || '').replace(/[\\/:*?"<>|#%\u0000-\u001f]+/g, '-').trim().slice(0, 150);
  return name || 'upload';
}

/** "media/65/": what an upload's Drive description starts with. */
function uploaderTag(purpose, user, email) {
  return `${purpose}/${user.empId || email}/`;
}

exports.driveUploadSession = onCall({ timeoutSeconds: 60 }, async (req) => {
  const email = String(req.auth?.token?.email || '').toLowerCase();
  if (!email) throw new HttpsError('unauthenticated', 'Sign in first.');
  const db = getFirestore();
  const user = (await db.collection('users').doc(email).get()).data();
  if (!user) throw new HttpsError('permission-denied', 'Only staff upload to the company Drive.');
  const purpose = PURPOSES[String(req.data?.purpose || '')];
  if (!purpose) throw new HttpsError('invalid-argument', 'Unknown upload.');
  if (!purpose.allowed(user)) throw new HttpsError('permission-denied', purpose.refusal);
  const mime = String(req.data?.mime || '').toLowerCase();
  if (!purpose.mimes.test(mime)) throw new HttpsError('invalid-argument', 'This kind of file cannot be uploaded here.');
  const size = Number(req.data?.size);
  if (!Number.isFinite(size) || size <= 0 || size > purpose.maxBytes) {
    throw new HttpsError('invalid-argument', 'The file is empty or too big.');
  }
  const name = cleanName(req.data?.name);
  const cfg = await driveConfig(db).catch((e) => {
    throw new HttpsError('failed-precondition', e.message);
  });
  let out;
  try {
    const res = await fetch(cfg.url, {
      method: 'POST',
      headers: { 'Content-Type': 'text/plain;charset=utf-8' },
      body: JSON.stringify({
        secret: cfg.secret,
        action: 'session',
        folderId: purpose.folderId,
        name,
        mime,
        size,
        key: `${uploaderTag(String(req.data.purpose), user, email)}${Date.now()}`,
      }),
      redirect: 'follow',
    });
    out = JSON.parse(await res.text());
  } catch (e) {
    console.error('drive upload session', e);
    throw new HttpsError('unavailable', 'Drive did not answer. Try again.');
  }
  if (!out || !out.ok || !out.uploadUrl) {
    throw new HttpsError('unavailable', String(out?.error || 'Drive did not open the upload.').slice(0, 200));
  }
  return { uploadUrl: out.uploadUrl, name };
});

/** After the phone's upload: anyone with the link can view the file (as before). */
exports.driveUploadShare = onCall({ timeoutSeconds: 60 }, async (req) => {
  const email = String(req.auth?.token?.email || '').toLowerCase();
  if (!email) throw new HttpsError('unauthenticated', 'Sign in first.');
  const db = getFirestore();
  const user = (await db.collection('users').doc(email).get()).data();
  if (!user) throw new HttpsError('permission-denied', 'Only staff upload to the company Drive.');
  const purpose = PURPOSES[String(req.data?.purpose || '')];
  if (!purpose || !purpose.allowed(user)) throw new HttpsError('permission-denied', 'Not allowed.');
  const fileId = String(req.data?.fileId || '');
  if (!/^[\w-]{10,}$/.test(fileId)) throw new HttpsError('invalid-argument', 'Not a Drive file.');
  const cfg = await driveConfig(db).catch((e) => {
    throw new HttpsError('failed-precondition', e.message);
  });
  const res = await fetch(cfg.url, {
    method: 'POST',
    headers: { 'Content-Type': 'text/plain;charset=utf-8' },
    // Only a file this person uploaded (its Drive description starts with
    // their tag, set by the server when the upload was opened), so nobody
    // can open up someone else's draft in the same folder.
    body: JSON.stringify({
      secret: cfg.secret,
      action: 'share',
      folderId: purpose.folderId,
      fileId,
      owner: uploaderTag(String(req.data.purpose), user, email),
    }),
    redirect: 'follow',
  });
  let out;
  try {
    out = JSON.parse(await res.text());
  } catch (_) {
    out = null;
  }
  if (!out || !out.ok) throw new HttpsError('unavailable', String(out?.error || 'Drive did not share the file.').slice(0, 200));
  return { ok: true };
});

exports._test = { PURPOSES, cleanName, uploaderTag };
