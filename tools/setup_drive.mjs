// Sets up the Instant Sale photo upload to the Drive folder.
//
// Step 1:  node tools/setup_drive.mjs <service-account.json>
//   Makes a secret (kept in tools/drive_secret.txt, not printed) and writes
//   tools/drive_upload_ready.gs. Open https://script.google.com (signed in as
//   the folder's owner) > New project, paste that file over the code, Save,
//   Deploy > New deployment > Web app, Execute as: Me, Who has access:
//   Anyone > Deploy (allow access when asked). Copy the Web app URL.
// Step 2:  node tools/setup_drive.mjs <service-account.json> <web app URL>
//   Checks the web app can reach the folder, saves it for the server
//   (server_config/drive) and sends the photos of sales that were waiting.
import { readFileSync, writeFileSync, existsSync } from 'fs';
import { randomBytes } from 'crypto';
import { dirname, join } from 'path';
import { fileURLToPath } from 'url';
import { initializeApp, cert } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

const here = dirname(fileURLToPath(import.meta.url));
const secretFile = join(here, 'drive_secret.txt');
const FOLDER_ID = '1pODxd6Uy8k_V6bpWwg98oyLem_xftFuf';
const [saPath, url] = process.argv.slice(2);
if (!saPath) {
  console.log('Usage: node tools/setup_drive.mjs <service-account.json> [web app URL]');
  process.exit(1);
}
if (!existsSync(secretFile)) writeFileSync(secretFile, randomBytes(24).toString('hex'));
const secret = readFileSync(secretFile, 'utf8').trim();

if (!url) {
  const code = readFileSync(join(here, 'drive_upload.gs'), 'utf8').replace('__SECRET__', secret);
  writeFileSync(join(here, 'drive_upload_ready.gs'), code);
  console.log('Wrote tools/drive_upload_ready.gs. Paste it into a new Apps Script project, deploy it as a web app');
  console.log('(Execute as: Me, Who has access: Anyone), then run this again with the Web app URL.');
  process.exit(0);
}
if (!/^https:\/\/script\.google\.com\/macros\/s\/[\w-]+\/exec$/.test(url)) {
  console.log('That does not look like a web app URL (https://script.google.com/macros/s/.../exec).');
  process.exit(1);
}
const res = await fetch(url, {
  method: 'POST',
  headers: { 'Content-Type': 'text/plain;charset=utf-8' },
  body: JSON.stringify({ secret, folderId: FOLDER_ID, ping: true }),
  redirect: 'follow',
});
const text = await res.text();
let out = {};
try { out = JSON.parse(text); } catch (_) { /* not JSON */ }
if (!out.ok) {
  console.log('The web app did not answer as expected:', out.error || `${res.status} ${text.slice(0, 120)}`);
  console.log('Check it was deployed with "Who has access: Anyone" and pasted from drive_upload_ready.gs.');
  process.exit(1);
}
console.log(`The web app reaches the folder "${out.folder}".`);

initializeApp({ credential: cert(JSON.parse(readFileSync(saPath, 'utf8'))) });
const db = getFirestore();
await db.collection('server_config').doc('drive').set({ url, secret, folderId: FOLDER_ID, setAt: new Date().toISOString() });
console.log('Saved for the server.');
const waiting = await db.collection('instant_sales').where('photosStatus', 'in', ['waiting', 'failed']).get();
for (const d of waiting.docs) await d.ref.update({ photosStatus: 'retry', photosError: '' });
console.log(`Sending the photos of ${waiting.size} sale(s) that were waiting.`);
process.exit(0);
