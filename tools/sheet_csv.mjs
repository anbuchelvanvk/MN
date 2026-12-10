// Read-only: one tab of the sale sheet as CSV (for functions/instant_sales_test.mjs).
// node tools/sheet_csv.mjs <service-account.json> "<tab>" <out.csv>
import { createRequire } from 'module';
import { writeFileSync } from 'fs';
const require = createRequire(import.meta.url);
const { GoogleAuth } = require('google-auth-library');
const [key, tab, out] = process.argv.slice(2);
const c = await new GoogleAuth({ keyFile: key, scopes: ['https://www.googleapis.com/auth/spreadsheets.readonly'] }).getClient();
const r = await c.request({ url: `https://sheets.googleapis.com/v4/spreadsheets/1pXI4Ky2QSekEPefqIltEiEpBIKt3WEfkIh6SazuCaEw/values/${encodeURIComponent(`'${tab}'!A1:T80`)}` });
const q = (v) => (/[",\n]/.test(String(v)) ? `"${String(v).replace(/"/g, '""')}"` : String(v));
writeFileSync(out, (r.data.values || []).map((row) => row.map(q).join(',')).join('\n'));
console.log('rows', (r.data.values || []).length);
