// Records a month's sales, schemes and converted leads in the monthly
// scorecard and each day's daily scorecard (what the server does on every
// change), e.g. after a deploy or to catch up.
// node tools/record_scorecards.mjs <service-account.json> [year] [month]
import { readFileSync } from 'fs';
import { createRequire } from 'module';
import { initializeApp, cert } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
const require = createRequire(import.meta.url);
initializeApp({ credential: cert(JSON.parse(readFileSync(process.argv[2], 'utf8'))) });
const { recompute } = require('../functions/scorecard_sales.js');
const now = new Date(Date.now() + 5.5 * 3600 * 1000);
const y = Number(process.argv[3]) || now.getUTCFullYear();
const m = Number(process.argv[4]) || now.getUTCMonth() + 1;
const last = new Date(Date.UTC(y, m, 0)).getUTCDate();
const today = now.getUTCFullYear() === y && now.getUTCMonth() + 1 === m ? now.getUTCDate() : last;
const days = Array.from({ length: today }, (_, i) => `${y}-${String(m).padStart(2, '0')}-${String(i + 1).padStart(2, '0')}`);
await recompute(getFirestore(), [{ y, m }], days);
console.log(`Recorded ${y}-${m} and ${days.length} days.`);
process.exit(0);
