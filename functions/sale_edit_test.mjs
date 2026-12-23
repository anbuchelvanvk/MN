// node functions/sale_edit_test.mjs: changing a saved sale or scheme
// rewrites its own row (never a second one), empties what was taken out, and
// moves the row when the date goes to another month. Runs against a small
// stand-in for the Google Sheets API; no real sheet is touched.
import assert from 'assert';
import { createRequire } from 'module';
const require = createRequire(import.meta.url);

const colIndex = (s) => [...s].reduce((n, ch) => n * 26 + ch.charCodeAt(0) - 64, 0) - 1;
class Sheets {
  constructor(tabs) { this.tabs = tabs; }
  tab(title) { return this.tabs.find((t) => t.title === title); }
  byId(id) { return this.tabs.find((t) => t.sheetId === id); }
  props(t) { return { sheetId: t.sheetId, title: t.title, index: 0, gridProperties: { columnCount: 78 } }; }
  set(title, a1, v) {
    const [, c, r] = /^([A-Z]+)(\d+)$/.exec(a1);
    const rows = this.tab(title).rows;
    while (rows.length < Number(r)) rows.push([]);
    const row = rows[Number(r) - 1];
    while (row.length <= colIndex(c)) row.push('');
    row[colIndex(c)] = typeof v === 'string' && v.startsWith("'") ? v.slice(1) : v;
  }
  async request({ url, data }) {
    const u = decodeURIComponent(url);
    if (u.includes('?fields=') || u.includes('?ranges=')) return { data: { sheets: this.tabs.map((t) => ({ properties: this.props(t) })) } };
    if (u.includes(':clear')) {
      const [, title, r] = /'(.+)'!B(\d+):/.exec(u);
      this.tab(title).rows[Number(r) - 1] = [];
      return { data: {} };
    }
    if (u.endsWith('/values:batchUpdate')) {
      for (const d of data.data) {
        const [, title, a1] = /^'(.+)'!(.+)$/.exec(d.range);
        this.set(title, a1, d.values[0][0]);
      }
      return { data: {} };
    }
    if (u.includes('/values/')) return { data: { values: structuredClone(this.tab(/'(.+)'!/.exec(u)[1]).rows) } };
    if (u.endsWith(':batchUpdate')) {
      const replies = data.requests.map((q) => {
        if (q.insertDimension) {
          const g = q.insertDimension.range;
          this.byId(g.sheetId).rows.splice(g.startIndex, 0, []);
        }
        if (q.deleteDimension) {
          const g = q.deleteDimension.range;
          this.byId(g.sheetId).rows.splice(g.startIndex, g.endIndex - g.startIndex);
        }
        if (q.duplicateSheet) {
          const t = { sheetId: 900 + this.tabs.length, title: q.duplicateSheet.newSheetName,
            rows: structuredClone(this.byId(q.duplicateSheet.sourceSheetId).rows) };
          this.tabs.push(t);
          return { duplicateSheet: { properties: this.props(t) } };
        }
        return {};
      });
      return { data: { replies } };
    }
    throw new Error(`not expected: ${u}`);
  }
}
let api;
const lib = require.resolve('google-auth-library');
require.cache[lib] = { id: lib, filename: lib, loaded: true,
  exports: { GoogleAuth: class { async getClient() { return { request: (q) => api.request(q) }; } } } };
const { _test } = require('./instant_sales.js');

const HEAD = ['', 'S.No', 'Bill No', 'Bill Date', 'Brand', 'Sale Value', 'Scheme Member', 'Scheme Member Value', 'Product',
  'Details', 'Mode of Payment', 'Bills ( VA )', 'Bills ( MC )', 'Which platform', 'Handle By', 'Sale Type', 'Grams',
  'Incentive %', 'with GST value', 'without GST value', 'Earn Value', 'Sale Kind', 'Actual VA'];
const total = ['', '', '', '', 'Total', 0];
const cells = (bill, product, value, day = '10/12') => [bill, day, 'MN Jewel Park', value, 'No', 'No', product, 'Ready Stock',
  'UPI', '13%', 'Nil', 'WhatsApp', 'Nisha', 'One to one', '0.50%', value, value * 0.97, 10];
const rec = (over) => ({ billDate: '2026-12-10T00:00:00.000', sheetTab: 'December 2026', totalGrams: 4, extraCells: [], ...over });
const fresh = () => {
  api = new Sheets([
    { sheetId: 0, title: 'Team Score', rows: [['', 'OCTOBER MONTHLY SCORECARD'], [], HEAD, ['', 1, '1', '01/10', 'MN Jewel Park', 5, '', '', 'X'], total] },
    { sheetId: 1833568072, title: 'Sheet16', rows: [['', 'S.No', 'Bill No', 'Date', 'Scheme', 'Value', 'Mode of Payment', 'Which platform', 'Handle By', 'Notes'], total] },
    { sheetId: 7, title: 'December 2026', rows: [['', 'DECEMBER MONTHLY SCORECARD'], [], HEAD, total] },
  ]);
};
const dec = () => api.tab('December 2026').rows;
const at = (r, h) => dec()[r - 1][HEAD.indexOf(h)];
const bills = (title = 'December 2026') => api.tab(title).rows.slice(3).map((r) => r[2]).filter(Boolean);

fresh();
const a = await _test.appendRow('sale', rec({ sheetCells: cells('10', 'Gold Stud', 1000), sheetTab: '',
  extraCells: [{ header: 'Actual VA', value: '13%' }] }));
await _test.appendRow('sale', rec({ sheetCells: cells('11', 'Gold Ring', 2000), sheetTab: '' }));
assert.deepStrictEqual(bills(), ['10', '11']);
assert.strictEqual(at(a.row, 'Actual VA'), '13%');

// Bill number, product and value all changed: the same row, the same S.No.
let on = { cells: cells('10', 'Gold Stud', 1000), heads: ['Actual VA'] };
let r = await _test.updateRow('sale', rec({ sheetCells: cells('12', 'Gold Chain', 1500), sheetOn: on, sheetRow: a.row }));
assert.strictEqual(r.row, a.row);
assert.deepStrictEqual(bills(), ['12', '11'], 'no second row');
assert.strictEqual(at(a.row, 'Product'), 'Gold Chain');
assert.strictEqual(at(a.row, 'Sale Value'), 1500);
assert.strictEqual(at(a.row, 'S.No'), 1);
assert.strictEqual(at(a.row, 'Actual VA'), '', 'an answer taken out is emptied');
assert.strictEqual(at(a.row, 'Grams'), '4.000g');

// The team moved the rows: found by what the row was, not by its number.
[dec()[a.row - 1], dec()[a.row]] = [dec()[a.row], dec()[a.row - 1]];
on = { cells: cells('12', 'Gold Chain', 1500), heads: [] };
r = await _test.updateRow('sale', rec({ sheetCells: cells('13', 'Gold Chain', 1500), sheetOn: on, sheetRow: a.row }));
assert.strictEqual(r.row, a.row + 1);
assert.deepStrictEqual(bills(), ['11', '13']);

// Run again after a time-out: still one row.
r = await _test.updateRow('sale', rec({ sheetCells: cells('13', 'Gold Chain', 1500), sheetOn: on, sheetRow: a.row }));
assert.deepStrictEqual(bills(), ['11', '13']);
// Someone else's row at the saved number is never written over.
r = await _test.updateRow('sale', rec({ sheetCells: cells('14', 'Gold Coin', 9), sheetOn: { cells: cells('99', 'Gone', 1), heads: [] }, sheetRow: a.row }));
assert.deepStrictEqual(bills(), ['11', '13', '14']);

// Another month: on that month's tab (made when needed), off this one.
const gone = [];
r = await _test.updateRow('sale', rec({ billDate: '2026-11-30T00:00:00.000', sheetCells: cells('11', 'Gold Ring', 2000, '30/11'),
  sheetOn: { cells: cells('11', 'Gold Ring', 2000), heads: [] }, sheetRow: a.row, _removed: async (...x) => gone.push(x) }));
assert.strictEqual(r.tab, 'November 2026');
assert.deepStrictEqual(bills('November 2026'), ['11']);
assert.deepStrictEqual(bills(), ['13', '14']);
assert.deepStrictEqual(gone, [['December 2026', a.row]]);

// Schemes the same way.
const sc = (bill, scheme, v) => [bill, '10/12/2026', scheme, v, 'App', 'WhatsApp', 'Nisha', ''];
const s1 = { date: '2026-12-10T00:00:00.000', sheetCells: sc('H1', 'Monthly Scheme (New)', 5000), extraCells: [{ header: 'Earn Value', value: 1 }] };
const p = await _test.appendRow('scheme', s1);
await _test.appendRow('scheme', { ...s1, sheetCells: sc('H2', 'Monthly Scheme (Old)', 100) });
const q = await _test.updateRow('scheme', { ...s1, sheetTab: p.tab, sheetRow: p.row, sheetCells: sc('H3', 'One Time Deposit', '8.000 g'),
  extraCells: [{ header: 'Earn Value', value: 2 }, { header: 'Deposit Value', value: 50 }], sheetOn: { cells: s1.sheetCells, heads: ['Earn Value'] } });
assert.strictEqual(q.row, p.row);
const st = api.tab('Schemes December 2026').rows;
assert.deepStrictEqual(st.slice(1, 3).map((x) => x[2]), ['H3', 'H2']);
assert.strictEqual(st[1][4], 'One Time Deposit');
assert.strictEqual(st[1][st[0].indexOf('Earn Value')], 2);
assert.strictEqual(st[1][st[0].indexOf('Deposit Value')], 50);
// The only row of a tab is emptied, not deleted (its formulas keep a row).
r = await _test.updateRow('sale', rec({ sheetTab: 'November 2026', sheetRow: 4, sheetCells: cells('11', 'Gold Ring', 2000),
  sheetOn: { cells: cells('11', 'Gold Ring', 2000, '30/11'), heads: [] } }));
assert.strictEqual(r.tab, 'December 2026');
assert.deepStrictEqual(bills('November 2026'), []);
assert.strictEqual(api.tab('November 2026').rows[4][4], 'Total', 'Total stays where it was');
assert.deepStrictEqual(bills(), ['13', '14', '11']);
console.log('sale_edit_test: ok');
