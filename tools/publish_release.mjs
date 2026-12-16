// Tells every phone a new version is out (the app shows "Version X is
// ready" with an Update button). Run AFTER the new APK is on the website
// (tools/build_release.ps1 puts it at /downloads/MN-Family.apk):
//   node tools/publish_release.mjs tools/service-account.json 1.5.42
// Optional 3rd argument: another download address for the APK.
import { initializeApp, cert } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { readFileSync } from 'fs';

const [saPath, version, url] = process.argv.slice(2);
if (!saPath || !/^\d+\.\d+\.\d+$/.test(version || '')) {
  console.error('Usage: node tools/publish_release.mjs <service-account.json> <version, e.g. 1.5.42> [apk url]');
  process.exit(1);
}
const apkUrl = url || 'https://mn-family.web.app/downloads/MN-Family.apk';
// The website answers a missing file with its home page (200 OK, HTML), so
// "200" alone proves nothing: it must be a real APK of a sensible size.
const head = await fetch(apkUrl, { method: 'HEAD' }).catch(() => null);
const type = head?.headers.get('content-type') || '';
const size = Number(head?.headers.get('content-length') || 0);
if (!head || !head.ok || type.includes('text/html') || size < 5e6) {
  console.error(`No app at ${apkUrl} (status ${head ? head.status : 'no answer'}, ${type || 'no type'}, ${size} bytes). Deploy it first.`);
  process.exit(1);
}
// The website must already be this version, or web users get a "Reload"
// bar that a reload cannot satisfy.
const site = new URL(apkUrl).origin;
const live = await fetch(`${site}/version.json`, { cache: 'no-store' }).then((r) => r.json()).catch(() => null);
if (site.endsWith('mn-family.web.app') && live?.version !== version) {
  console.error(`The website is on ${live?.version ?? 'an unknown version'}, not ${version}. Deploy hosting first.`);
  process.exit(1);
}
initializeApp({ credential: cert(JSON.parse(readFileSync(saPath))) });
// merge: an App Store page (iosUrl) set once in the console stays.
await getFirestore().collection('app_settings').doc('release').set({
  latest: version,
  apkUrl,
  publishedAt: new Date().toISOString(),
}, { merge: true });
console.log(`Published ${version}: phones on older versions now see the update bar.`);
