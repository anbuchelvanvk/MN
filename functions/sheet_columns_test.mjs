// node functions/sheet_columns_test.mjs: rows go under their headings even
// when the team adds columns (December 2026 added Grams and Quantity).
import assert from 'assert';
import { createRequire } from 'module';
const require = createRequire(import.meta.url);
const { _test } = require('./instant_sales.js');

const dec = [, 'S.No', 'Bill No', 'Bill Date', 'Brand', 'Sale Value', 'Scheme Member ', 'Scheme Member Value', 'Product', 'Details',
  'Mode of Payment ', 'Bills ( VA )', 'Bills ( MC )', 'Which platform', 'Handle By', 'Sale Type', 'Grams', 'Quantity',
  'Incentive %', 'with GST value', 'without GST value', 'Earn Value ', 'Quantity', 'Total Grams', 'Silver Type', 'Full Price',
  'Paid Of Full Price'].map((v) => v ?? '');
const cols = _test.cellColumns('sale', dec);
assert.deepStrictEqual(cols.map(_test.colName),
  ['C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', 'N', 'O', 'P', 'S', 'T', 'U', 'V']);
const cells = ['1587', '10/12', 'MN Jewel Park', 10236, 'No', 'No', 'Silver Kanti', 'Ready Stock', 'Cash Free', 'Nil',
  'Rs. 400 / g', 'WhatsApp', 'Gokulakrishnan', 'Direct Sale', '₹5 / g', 10236, 9928.92, 44];
const w = _test.rowWrites(21, 6, cells, cols);
assert.strictEqual(w.P21, 'Direct Sale');
assert.strictEqual(w.S21, '₹5 / g');
assert.strictEqual(w.T21, 10236);
assert.strictEqual(w.U21, 9928.92);
assert.strictEqual(w.V21, 44);
assert.strictEqual(w.Q21, undefined, 'Grams is not one of the row cells');
assert.strictEqual(w.D21, "'10/12");

// Grams and Quantity filled from the record; Total Grams not repeated.
const ex = _test.recordExtras('sale', { totalGrams: 8.8, quantity: 0 }, dec,
  [{ header: 'Total Grams', value: '8.800 g' }, { header: 'Silver Type', value: 'Silver Jewellery' }]);
assert.deepStrictEqual(ex, [{ header: 'Grams', value: '8.800g' }, { header: 'Quantity', value: 1 },
  { header: 'Silver Type', value: 'Silver Jewellery' }]);
const placed = _test.extraColumns(dec, 'T', [...ex, { header: 'Bill Photo', value: 'x' }],
  cols.filter((c) => c >= 0));
assert.strictEqual(placed.cells[16], '8.800g', 'Grams in Q');
assert.strictEqual(placed.cells[17], 1, 'Quantity in R (the first one)');
assert.strictEqual(placed.cells[24], 'Silver Jewellery', 'Silver Type in Y');
assert.deepStrictEqual(placed.headers, { 27: 'Bill Photo' }, 'a new heading in AB');

// The template (no added columns) is unchanged: C..T.
const tmpl = [, 'S.No', 'Bill No', 'Bill Date', 'Brand', 'Sale Value', 'Scheme Member ', 'Scheme Member Value', 'Product',
  'Details', 'Mode of Payment ', 'Bills ( VA )', 'Bills ( MC )', 'Which platform', 'Handle By', 'Sale Type', 'Incentive %',
  'with GST value', 'without GST value', 'Earn Value '].map((v) => v ?? '');
assert.deepStrictEqual(_test.cellColumns('sale', tmpl), [...Array(18).keys()].map((i) => i + 2));
assert.deepStrictEqual(_test.cellColumns('sale', []), [...Array(18).keys()].map((i) => i + 2), 'no heading row: C..T');

// Per-person lines under Total follow the moved columns (name in S, earn in T).
const rows = [];
rows[14] = dec;
rows[21] = ['', '6', '', '', 'Total'];
rows[25] = Object.assign(Array(20).fill(''), { 18: 'Kaaviya', 19: '0' });
const sum = _test.summaryCells('sale', rows, 16, 21, 22, 1, cols);
assert.strictEqual(sum.T27, '=SUMIF(O16:O21,S27,V16:V21)');

// Scheme tab: its own headings.
const sh = [, 'S.No', 'Bill No', 'Date', 'Scheme', 'Value', 'Mode of Payment ', 'Which platform', 'Handle By', 'Notes']
  .map((v) => v ?? '');
assert.deepStrictEqual(_test.cellColumns('scheme', sh), [2, 3, 4, 5, 6, 7, 8, 9]);
console.log('sheet columns: ok');

// Handle By as the dropdown has it.
const opts = ['Gokul', 'Kaaviya', 'Nisha', 'Asha'];
assert.strictEqual(_test.dropdownName('Gokulakrishnan', opts), 'Gokul');
assert.strictEqual(_test.dropdownName('Kaaviya', opts), 'Kaaviya');
assert.strictEqual(_test.dropdownName('Bernet', opts), 'Bernet', 'no match: as it is');
assert.strictEqual(_test.dropdownName('Mithra', []), 'Mithra');
console.log('handler names: ok');
assert.strictEqual(_test.handlerName('Bernet', 'Bernet asha', opts), 'Asha');
assert.strictEqual(_test.handlerName('Gokulakrishnan', 'Gokulakrishnan K', opts), 'Gokul');
assert.strictEqual(_test.handlerName('Mithra', 'Mithra M', opts), 'Mithra');
console.log('full names: ok');

// Added columns styled like the table.
const st = _test.styleRequests('sale', 7, [{ startRowIndex: 13, endRowIndex: 14, startColumnIndex: 1, endColumnIndex: 22 }],
  14, 20, cols, 21, 26, { 22: 'Silver Type', 23: 'Full Price', 24: 'Paid Of Full Price', 25: 'Bill Photo', 26: 'Product Photos' });
const heading = st[0].copyPaste;
assert.deepStrictEqual([heading.source.startColumnIndex, heading.destination.startColumnIndex, heading.destination.endColumnIndex], [21, 22, 27]);
assert.ok(st.some((x) => x.unmergeCells) && st.some((x) => x.mergeCells?.range.endColumnIndex === 27), 'banner widened to AA');
const rowsFmt = st.find((x) => x.copyPaste && x.copyPaste.source.startRowIndex === 15);
assert.deepStrictEqual([rowsFmt.copyPaste.source.startRowIndex, rowsFmt.copyPaste.source.endRowIndex], [15, 21], 'each row like its own Earn Value');
const price = st.find((x) => x.repeatCell && x.repeatCell.range.startColumnIndex === 23);
assert.strictEqual(price.repeatCell.cell.userEnteredFormat.numberFormat.pattern, '₹#,##0.00');
const lc = _test.linkCell(7, 20, 26, [{ name: 'a_1.jpg', url: 'u1' }, { name: 'a_2.jpg', url: 'u2' }]).updateCells;
assert.strictEqual(lc.rows[0].values[0].userEnteredValue.stringValue, 'a_1.jpg\na_2.jpg');
assert.deepStrictEqual(lc.rows[0].values[0].textFormatRuns.map((r) => [r.startIndex, r.format.link.uri]), [[0, 'u1'], [8, 'u2']]);
console.log('styling: ok');
assert.strictEqual(rowsFmt.copyPaste.source.startColumnIndex, 21, 'borders from Earn Value (V)');
assert.strictEqual(st.find((x) => x.repeatCell && x.repeatCell.range.startColumnIndex === 24).repeatCell.cell.userEnteredFormat.numberFormat.type, 'PERCENT');
console.log('borders and formats: ok');
