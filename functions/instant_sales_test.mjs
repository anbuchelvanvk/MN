// node functions/instant_sales_test.mjs <team-score.csv>
import { readFileSync } from 'fs';
import { createRequire } from 'module';
const require = createRequire(import.meta.url);
const assert = require('assert');
const { _test } = require('./instant_sales.js');

function parseCsv(text) {
  const rows = []; let row = []; let cell = ''; let q = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (q) { if (ch === '"' && text[i + 1] === '"') { cell += '"'; i++; } else if (ch === '"') q = false; else cell += ch; continue; }
    if (ch === '"') q = true; else if (ch === ',') { row.push(cell); cell = ''; } else if (ch === '\n') { row.push(cell); rows.push(row); row = []; cell = ''; } else if (ch !== '\r') cell += ch;
  }
  if (cell || row.length) { row.push(cell); rows.push(row); }
  return rows;
}

// Checks against a real tab of the sale sheet (real names and sales, so it is
// not kept in the project). Without one there is nothing to check: say so
// and skip, instead of crashing the normal test run.
if (!process.argv[2]) {
  console.log('SKIP instant_sales_test: needs the team score tab as CSV.');
  console.log('  node tools/sheet_csv.mjs ... > team.csv, then: node functions/instant_sales_test.mjs team.csv');
  process.exit(0);
}
const rows = parseCsv(readFileSync(process.argv[2], 'utf8'));
const p = _test.placeRow(rows);
const totalRow = rows.findIndex((r) => (r[4] || '').trim() === 'Total');
assert.strictEqual(p.insertAt, totalRow, 'goes just above the Total row');
assert.strictEqual(p.insert, true);
assert.strictEqual(p.sno, 25, 'next S.No after 24');
const r1935 = rows.findIndex((r) => (r[2] || '').trim() === '1935');
const c1935 = rows[r1935].slice(2);
assert.strictEqual(_test.alreadyOnSheet(rows, 'sale', c1935), r1935, 'bill 1935 is there');
assert.strictEqual(_test.alreadyOnSheet(rows, 'sale', c1935, 1), -1, 'a second, equal product of 1935 is not');
const other = [...c1935]; other[6] = 'Another product';
assert.strictEqual(_test.alreadyOnSheet(rows, 'sale', other), -1, 'another product on bill 1935 is not there yet');
assert.strictEqual(_test.alreadyOnSheet(rows, 'sale', ['9999', '31/10', 'MN Jewel Park']), -1);
// Another product on bill 1935 goes right under it, with its S.No.
const hdr = rows.findIndex((r) => (r[1] || '').trim() === 'S.No');
const u = _test.placeUnderBill(rows, hdr, other);
assert.strictEqual(u.insertAt, r1935 + 1);
assert.strictEqual(String(u.sno), String(rows[r1935][1]).trim());
assert.strictEqual(_test.placeUnderBill(rows, hdr, ['9999', '', 'MN Jewel Park']), null);
const vad = [...other]; vad[2] = 'Vadivam';
assert.strictEqual(_test.placeUnderBill(rows, hdr, vad), null, 'bill numbers are per brand');
assert.deepStrictEqual(_test.rowFor(25, ['1', '06/12', 'x']), [25, '1', "'06/12", 'x'], 'date kept as text');
assert.deepStrictEqual(_test.rowFor(3, ['b', '06/12/2026']), [3, 'b', "'06/12/2026"]);

// After a row goes in at sheet row 40, Total is row 41.
const cells = _test.summaryCells('sale', rows, 16, 40, 41, 1);
assert.strictEqual(cells.B41, '=COUNTUNIQUE(C16:C40)');
assert.strictEqual(cells.F41, '=SUM(F16:F40)');
assert.strictEqual(cells.F5, '=SUM(F16:F40)', 'TOTAL SALES / ORDER');
assert.strictEqual(cells.J5, '=COUNTUNIQUE(C16:C40)', 'SALES ORDERS');
const kaaviya = rows.findIndex((r) => (r[16] || '').trim() === 'Kaaviya');
const gokul = rows.findIndex((r) => (r[16] || '').trim() === 'Gokul');
assert.strictEqual(cells[`R${kaaviya + 2}`], `=SUMIF(O16:O40,Q${kaaviya + 2},T16:T40)`, "Kaaviya's earn, one row lower");
assert.ok(cells[`R${gokul + 2}`]);

// A new month's tab: header, one blank row, Total -> the blank row is used.
const blankTab = [...rows.slice(0, 15), ['', '', '', '', '', '', ''], rows[totalRow], ...rows.slice(totalRow + 1)];
const b = _test.placeRow(blankTab);
assert.strictEqual(b.insertAt, 15);
assert.strictEqual(b.insert, false);
assert.strictEqual(b.sno, 1);
const bc = _test.summaryCells('sale', blankTab, 16, 16, 17, 0);
assert.strictEqual(bc.B17, '=COUNTUNIQUE(C16:C16)');
const k2 = blankTab.findIndex((r) => (r[16] || '').trim() === 'Kaaviya');
assert.strictEqual(bc[`R${k2 + 1}`], `=SUMIF(O16:O16,Q${k2 + 1},T16:T16)`, 'rows under Total stay put');

// Month titles.
const t = _test.titleCells(rows, 11, 2026);
assert.ok(Object.values(t).includes('DECEMBER MONTHLY SCORECARD'));
assert.ok(Object.values(t).includes('1st Dec to 31st Dec 2026, Total Score'));
assert.ok(Object.values(_test.titleCells(rows, 10, 2026)).includes('1st Nov to 30th Nov 2026, Total Score'));

// The scheme figures at the top point at the month's scheme tab.
const link = _test.schemeLinkCells(rows, 'Schemes December 2026');
assert.match(link.F10, /One Time Deposit/);
assert.match(link.J10, /SUMIF\(INDIRECT\("'Schemes December 2026'!E4:E2000"\),"Monthly\*"/);
assert.strictEqual(Object.keys(link).length, 2);

// Scheme tab (Sheet16): Total in column B, sum in C.
if (process.argv[3]) {
  const sr = parseCsv(readFileSync(process.argv[3], 'utf8'));
  const sp = _test.placeRow(sr);
  const st = sr.findIndex((r) => (r[4] || '').trim() === 'Total');
  assert.strictEqual(sp.insertAt, st);
  assert.strictEqual(sp.sno, 13);
  assert.deepStrictEqual(_test.summaryCells('scheme', sr, 4, 16, 17), { F17: '=SUM(F4:F16)' });
  assert.notStrictEqual(_test.alreadyOnSheet(sr, 'scheme', ['HE11442', '11/10/2026', 'Monthly Scheme (New)']), -1);
}
assert.match(_test.reason({ response: { status: 403 } }), /not shared/);
console.log('instant_sales ok');
