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

const rows = parseCsv(readFileSync(process.argv[2], 'utf8'));
const p = _test.placeRow(rows);
const totalRow = rows.findIndex((r) => (r[4] || '').trim() === 'Total');
assert.strictEqual(p.insertAt, totalRow, 'goes just above the Total row');
assert.strictEqual(p.hasTotal, true);
assert.strictEqual(p.sno, 25, 'next S.No after 24');
assert.notStrictEqual(_test.alreadyOnSheet(rows, '1935', 'MN Jewel Park'), -1, 'bill 1935 is there');
assert.strictEqual(_test.alreadyOnSheet(rows, '9999', 'MN Jewel Park'), -1);
// A tab with no Total row: after the last sale.
const noTotal = rows.slice(0, totalRow);
assert.strictEqual(_test.placeRow(noTotal).insertAt, totalRow);
assert.match(_test.reason({ response: { status: 403 } }), /not shared/);
assert.deepStrictEqual(_test.rowFor(25, ['1', '06/12', 'x']), [25, '1', "'06/12", 'x'], 'date kept as text');
assert.deepStrictEqual(_test.totalCells(16, 40), { b: '=COUNTA(C16:C40)', f: '=SUM(F16:F40)' });
assert.strictEqual(p.header + 2, 16, 'first sale row is 16');
console.log('instant_sales ok: inserts at sheet row', p.insertAt + 1, 'S.No', p.sno);
