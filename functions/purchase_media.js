// Purchase Department parcel media -> the "Purchase Department" Drive folder.
//
// Photos: the app stores each one (JPEG, as text) in purchase_photos/{id};
// one meant for Drive has driveName ("MN-PCL-261213-7KQ2_P1_Product.jpg"...)
// and driveStatus 'pending'. purchasePhotosToDrive sends it to the Drive
// upload web app (tools/drive_upload.gs) and writes back driveStatus
// 'added', driveUrl and driveFileId (the photo stays, for the app).
//
// Videos (the unboxing video, often hundreds of MB) do not pass through the
// server: purchaseVideoSession checks the caller is in the Purchase
// Department and asks the web app to open a Drive upload for that one file
// ("<parcel ID>_Unboxing.mp4"); the phone sends the video straight to it.
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { getFirestore } = require('firebase-admin/firestore');

const FOLDER_ID = '1BsqWrFpYC0XTesnO5arudNOYMIOAd1CT';
const PARCEL_ID = /^MN-PCL-\d{6}-[A-Z0-9]{4}$/;

async function driveConfig(db) {
  const snap = await db.collection('server_config').doc('drive').get();
  const cfg = snap.exists ? snap.data() : null;
  if (!cfg || !cfg.url || !cfg.secret) throw new Error('The Drive folder upload is not set up yet.');
  return cfg;
}

async function callScript(cfg, body) {
  const res = await fetch(cfg.url, {
    method: 'POST',
    headers: { 'Content-Type': 'text/plain;charset=utf-8' },
    body: JSON.stringify({ secret: cfg.secret, folderId: FOLDER_ID, ...body }),
    redirect: 'follow',
  });
  const text = await res.text();
  let out;
  try {
    out = JSON.parse(text);
  } catch (_) {
    throw new Error(`Drive upload answered ${res.status}: ${text.slice(0, 120)}`);
  }
  if (!out.ok) throw new Error(`Drive upload: ${out.error || 'failed'}`);
  return out;
}

/** "Lakshmi Priya, Purchase Head, Purchase Department" -> in the Purchase Department. */
function isPurchase(user) {
  return /purchase/i.test(String(user.dept || '')) || /purchase/i.test(String(user.role || ''));
}

exports.purchaseVideoSession = onCall({ timeoutSeconds: 60 }, async (req) => {
  const email = String(req.auth?.token?.email || '').toLowerCase();
  if (!email) throw new HttpsError('unauthenticated', 'Sign in first.');
  const db = getFirestore();
  const user = (await db.collection('users').doc(email).get()).data();
  if (!user || !isPurchase(user)) throw new HttpsError('permission-denied', 'Only the Purchase Department uploads the unboxing video.');
  const parcelId = String(req.data?.parcelId || '');
  const size = Number(req.data?.size);
  const ext = String(req.data?.ext || 'mp4').toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 4) || 'mp4';
  const mime = /^video\/[\w.+-]+$/.test(String(req.data?.mime || '')) ? String(req.data.mime) : 'video/mp4';
  if (!PARCEL_ID.test(parcelId)) throw new HttpsError('invalid-argument', 'Not a parcel ID.');
  if (!Number.isFinite(size) || size <= 0 || size > 5 * 1024 * 1024 * 1024) {
    throw new HttpsError('invalid-argument', 'The video size is not right (up to 5 GB).');
  }
  const parcel = await db.collection('purchase_inwards').doc(parcelId).get();
  if (!parcel.exists) throw new HttpsError('not-found', 'This parcel was not found.');
  const name = `${parcelId}_Unboxing.${ext}`;
  let out;
  try {
    out = await callScript(await driveConfig(db), { action: 'session', name, mime, size, key: `${parcelId}/unboxing/${Date.now()}` });
  } catch (e) {
    console.error('video session', parcelId, e);
    throw new HttpsError('unavailable', String(e?.message || e).slice(0, 200));
  }
  if (!out.uploadUrl) throw new HttpsError('unavailable', 'Drive did not open the upload.');
  return { uploadUrl: out.uploadUrl, name };
});

exports.purchasePhotosToDrive = onDocumentWritten(
  { document: 'purchase_photos/{id}', maxInstances: 3, timeoutSeconds: 120, memory: '256MiB' },
  async (event) => {
    const after = event.data?.after;
    if (!after?.exists) return;
    const photo = after.data();
    const st = photo.driveStatus || '';
    if (!photo.driveName || (st !== 'pending' && st !== 'retry')) return;
    const db = getFirestore();
    const ref = after.ref;
    const claimed = await db.runTransaction(async (tx) => {
      const s = (await tx.get(ref)).data()?.driveStatus || '';
      if (s !== 'pending' && s !== 'retry') return false;
      tx.update(ref, { driveStatus: 'uploading' });
      return true;
    });
    if (!claimed) return;
    try {
      const name = String(photo.driveName).replace(/[\\/:*?"<>|#%]+/g, '-');
      const out = await callScript(await driveConfig(db), {
        name,
        key: `purchase/${event.params.id}`,
        mime: photo.mime || 'image/jpeg',
        data: photo.data,
      });
      await ref.update({ driveStatus: 'added', driveUrl: out.url, driveFileId: out.id, driveError: '' });
    } catch (e) {
      console.error('purchase photo to Drive', event.params.id, e);
      await ref.update({ driveStatus: 'failed', driveError: String(e?.message || e).slice(0, 200) });
    }
  },
);

exports._test = { isPurchase, PARCEL_ID };
