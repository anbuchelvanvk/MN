// Instant Sale photos -> the team's Google Drive folder.
//
// The app stores each photo (JPEG, as text) in instant_sale_photos/{id} and
// the sale lists them (billPhotoIds, productPhotoIds) with photosStatus
// 'pending'. This sends each one to the Drive upload web app (a Google Apps
// Script the folder's owner deployed, see tools/drive_upload.gs), which
// saves it in the folder as "<Bill No>_Bill.jpg", "<Bill No>_Bill_2.jpg",
// "<Bill No>_ProductImage.jpg", "<Bill No>_ProductImage_2.jpg" ...
// (A service account has no Drive space of its own, so it cannot save files
// in a personal Drive folder directly.)
//
// Then the sale gets photoLinks and photosStatus 'added', the photo records
// are deleted, and the links go on the sale's sheet row ("Bill Photo",
// "Product Photos"). Until the web app is set up (server_config/drive:
// {url, secret}) the sale waits with photosStatus 'waiting'; the app's
// "Try again" (or tools/setup_drive.mjs) sends it again.
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { getFirestore } = require('firebase-admin/firestore');

const FOLDER_ID = '1pODxd6Uy8k_V6bpWwg98oyLem_xftFuf';

/** "1935" -> a safe file name part (no slashes or odd characters). */
function safeBill(billNo) {
  const s = String(billNo || '').trim().replace(/[\\/:*?"<>|#%]+/g, '-').replace(/\s+/g, ' ');
  return s || 'NoBill';
}

/** The Drive name of the [n]th (1-based) photo of [kind] ('bill'/'product'). */
function photoName(billNo, kind, n) {
  const base = `${safeBill(billNo)}_${kind === 'bill' ? 'Bill' : 'ProductImage'}`;
  return `${n > 1 ? `${base}_${n}` : base}.jpg`;
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/** A photo record; the app may still be saving it, so wait a little. */
async function photoDoc(db, id) {
  for (let i = 0; i < 6; i++) {
    const s = await db.collection('instant_sale_photos').doc(id).get();
    if (s.exists) return s.data();
    await sleep(2000);
  }
  return null;
}

async function upload(cfg, body) {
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

async function sendPhotos(db, ref, sale) {
  const cfgSnap = await db.collection('server_config').doc('drive').get();
  const cfg = cfgSnap.exists ? cfgSnap.data() : null;
  if (!cfg || !cfg.url || !cfg.secret) {
    await ref.update({ photosStatus: 'waiting', photosError: 'The Drive folder upload is not set up yet.' });
    return;
  }
  const jobs = [
    // Another product on the same bill goes on counting from where the
    // bill's earlier products stopped ("1935_ProductImage_3").
    ...(sale.billPhotoIds || []).map((id, i) => ({ id, kind: 'bill', n: (Number(sale.billPhotoStart) || 1) + i })),
    ...(sale.productPhotoIds || []).map((id, i) => ({
      id, kind: 'product', n: (Number(sale.productPhotoStart) || 1) + i,
    })),
  ];
  const links = [];
  for (const j of jobs) {
    const name = photoName(sale.billNo, j.kind, j.n);
    const done = (sale.photoLinks || []).find((l) => l.key === j.id);
    if (done) {
      links.push(done);
      continue;
    }
    const p = await photoDoc(db, j.id);
    if (!p || !p.data) throw new Error(`Photo ${name} was not found (it may not have finished saving).`);
    const out = await upload(cfg, {
      name,
      altName: name.replace(/\.jpg$/, ` (${String(sale.brand || '').trim() || sale.id}).jpg`),
      key: `${sale.id}/${j.id}`,
      mime: p.mime || 'image/jpeg',
      data: p.data,
    });
    links.push({ key: j.id, name: out.name || name, url: out.url, fileId: out.id });
  }
  await ref.update({ photoLinks: links, photosStatus: 'added', photosError: '', photosAddedAt: new Date().toISOString() });
  await Promise.all(jobs.map((j) => db.collection('instant_sale_photos').doc(j.id).delete().catch(() => {})));
  // The links on the sheet row, if the row is there already (otherwise the
  // sheet function writes them with the row).
  const now = (await ref.get()).data() || {};
  if (now.sheetStatus === 'added' && now.sheetTab && now.sheetRow && sale.smokeTest !== true) {
    await require('./instant_sales').writePhotoLinks(now.sheetTab, now.sheetRow, links);
  }
}

exports.salePhotosToDrive = onDocumentWritten(
  { document: 'instant_sales/{id}', region: 'asia-south1', maxInstances: 2, timeoutSeconds: 300, memory: '512MiB' },
  async (event) => {
    const after = event.data?.after;
    if (!after?.exists) return;
    const sale = { id: event.params.id, ...after.data() };
    const st = sale.photosStatus || '';
    if (st !== 'pending' && st !== 'retry') return;
    if (!(sale.billPhotoIds || []).length && !(sale.productPhotoIds || []).length) return;
    const db = getFirestore();
    const ref = after.ref;
    const claimed = await db.runTransaction(async (tx) => {
      const s = (await tx.get(ref)).data()?.photosStatus || '';
      if (s !== 'pending' && s !== 'retry') return false;
      tx.update(ref, { photosStatus: 'uploading' });
      return true;
    });
    if (!claimed) return;
    try {
      await sendPhotos(db, ref, sale);
    } catch (e) {
      console.error('photos to Drive', event.params.id, e);
      await ref.update({ photosStatus: 'failed', photosError: String(e?.message || e).slice(0, 200) });
    }
  },
);

exports._test = { photoName, safeBill };
