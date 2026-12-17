// Runs by itself before every `firebase deploy --only hosting` (see the
// "predeploy" entry in firebase.json) and stops the deploy when the website
// would go out broken:
//  - the web build is from another version than pubspec.yaml (stale build);
//  - main.dart.js was built without --minify (this Flutter version does not
//    minify unless asked: 21 MB instead of 7 for every visitor);
//  - a web plugin the app uses is missing from the build (Flutter can reuse
//    an old plugin list: Upload then fails with MissingPluginException);
//  - the phone APK behind the in-app "Update" button would be missing (the
//    site answers any missing address with its home page, so phones would
//    "download" a web page).
import { existsSync, readFileSync, statSync, readdirSync, mkdirSync, copyFileSync } from 'fs';
import { join } from 'path';

const fail = (m) => {
  console.error(`\nDeploy stopped: ${m}\n`);
  process.exit(1);
};
const web = 'build/web';
if (!existsSync(join(web, 'index.html'))) fail('there is no web build. Run tools\\build_release.ps1 first.');

const version = (readFileSync('pubspec.yaml', 'utf8').match(/^version:\s*([\d.]+)/m) || [])[1];
const built = JSON.parse(readFileSync(join(web, 'version.json'), 'utf8')).version;
if (built !== version) fail(`the web build is version ${built} but pubspec.yaml says ${version}. Rebuild the web app.`);

const js = statSync(join(web, 'main.dart.js')).size;
if (js > 12e6) {
  fail(`main.dart.js is ${(js / 1e6).toFixed(1)} MB, so it was built without --minify. ` +
    'Build with: flutter build web --release -O 4 --minify');
}

// Web plugins that must be in the build, by a piece of text only their web
// code has. Add a line when a new web plugin is used.
const webPluginMarks = {
  file_picker: '__file_picker_web-file-input',
};
{
  const deps = JSON.parse(readFileSync('.flutter-plugins-dependencies', 'utf8'));
  const usedOnWeb = new Set((deps.plugins?.web ?? []).map((p) => p.name));
  const code = readFileSync(join(web, 'main.dart.js'), 'utf8');
  for (const [name, mark] of Object.entries(webPluginMarks)) {
    if (usedOnWeb.has(name) && !code.includes(mark)) {
      fail(`the web build has no ${name} (an old plugin list was reused). ` +
        'Run tools\\build_release.ps1 again: it clears the old list first.');
    }
  }
}

// The APK for the Update button: always the newest in releases\ (this
// version's once built), so an old copy never lingers behind the button.
const apkOut = join(web, 'downloads', 'MN-Family.apk');
{
  const num = (f) => (f.match(/v([\d.]+)\.apk$/) || [])[1]?.split('.').map(Number) ?? [];
  const newer = (a, b) => {
    const x = num(a), y = num(b);
    for (let i = 0; i < Math.max(x.length, y.length); i++) if ((x[i] || 0) !== (y[i] || 0)) return (y[i] || 0) - (x[i] || 0);
    return 0;
  };
  const apks = existsSync('releases')
    ? readdirSync('releases').filter((f) => /^MN-Family-v[\d.]+\.apk$/.test(f)).sort(newer)
    : [];
  if (!apks.length) fail('no phone APK in releases\\ to put behind the Update button.');
  mkdirSync(join(web, 'downloads'), { recursive: true });
  copyFileSync(join('releases', apks[0]), apkOut);
  console.log(`Update button download: releases/${apks[0]}`);
}
if (statSync(apkOut).size < 5e6) fail(`${apkOut} is too small to be the app.`);
console.log(`Web ${version} checked: minified (${(js / 1e6).toFixed(1)} MB), APK in place.`);
