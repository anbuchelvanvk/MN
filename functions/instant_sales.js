// Instant Sale: sales and scheme joinings saved in the app are added as rows
// on the online team's sale sheet, each on its month's own tab.
//
//  * instant_sales/{id}  -> tab "<Month> <Year>" (e.g. "December 2026"),
//    made from the "Team Score" tab the first time (its sale rows cleared,
//    its title set to the month). The "Team Score" tab itself is used for
//    the month its title names (October 2026).
//  * scheme_sales/{id}   -> tab "Schemes <Month> <Year>", made from the
//    scheme tab ("Sheet16").
//
// A row goes just above the tab's "Total" row with the next S.No. After
// each row the Total row (and, on sale tabs, the summary at the top and each
// person's earn under Total) is set to formulas that cover every row, so
// they stay right as rows are added.
//
// The app works the row out (sheetCells, from column C); this places it.
// The record's sheetStatus becomes 'added' (with the tab and row) or
// 'failed' (with the reason); the app's "Try again" sets it to 'retry'.
//
// The sheet must be shared (Editor) with this function's service account,
// and the Google Sheets API must be on for the project.
const { withServerIncentive } = require('./incentive');
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { getFirestore } = require('firebase-admin/firestore');
const { GoogleAuth } = require('google-auth-library');

const SHEET_ID = '1pXI4Ky2QSekEPefqIltEiEpBIKt3WEfkIh6SazuCaEw';
const API = `https://sheets.googleapis.com/v4/spreadsheets/${SHEET_ID}`;
const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
  'November', 'December'];

const KINDS = {
  sale: {
    templateGid: 0, // "Team Score"
    tabName: (m, y) => `${MONTHS[m]} ${y}`,
    cells: 18, // C (Bill No) .. T (Earn Value) on the template
    lastCol: 'T',
    // Each cell's heading: the cell goes under it wherever the team has
    // moved it (they add columns such as Grams and Quantity).
    heads: ['Bill No', 'Bill Date', 'Brand', 'Sale Value', 'Scheme Member', 'Scheme Member Value', 'Product', 'Details',
      'Mode of Payment', 'Bills ( VA )', 'Bills ( MC )', 'Which platform', 'Handle By', 'Sale Type', 'Incentive %',
      'with GST value', 'without GST value', 'Earn Value'],
    // A bill can have several products (one row each): the same bill, brand,
    // product and value.
    sameRow: (r, cells) => clean(r[2]) === clean(cells[0]) && clean(r[4]) === clean(cells[2]) &&
      clean(r[8]) === clean(cells[6]) && num(r[5]) === num(cells[3]),
  },
  scheme: {
    templateGid: 1833568072, // "Sheet16" (TEAM SCHEME PERFORMANCE)
    tabName: (m, y) => `Schemes ${MONTHS[m]} ${y}`,
    cells: 8, // C (Bill No) .. J (Notes)
    lastCol: 'J',
    heads: ['Bill No', 'Date', 'Scheme', 'Value', 'Mode of Payment', 'Which platform', 'Handle By', 'Notes'],
    sameRow: (r, cells) => clean(r[2]) === clean(cells[0]) && clean(r[4]) === clean(cells[2]),
  },
};

let _client;
async function client() {
  if (!_client) {
    _client = await new GoogleAuth({ scopes: ['https://www.googleapis.com/auth/spreadsheets'] }).getClient();
  }
  return _client;
}

const clean = (v) => String(v ?? '').trim().toLowerCase();
// Headings compared without spaces, brackets or case ("Bills ( VA )" = "bills(va)").
const norm = (v) => clean(v).replace(/[^a-z0-9%]/g, '');
// Every column a row may use (wide enough for the added ones).
const WIDE = 'BZ';
const num = (v) => Number(String(v ?? '').replace(/[^0-9.-]/g, '')) || 0;
const isTotal = (r) => [1, 2, 3, 4].some((i) => clean((r || [])[i]) === 'total');

/**
 * Where a new row goes on a tab's rows (as the Sheets API returns them,
 * row 0 = sheet row 1): the header row ("S.No / Bill No"), the index of the
 * "Total" row under it (the new row is put there, pushing Total down), and
 * the next S.No. Columns: A blank, B S.No, C Bill No, ...
 */
function placeRow(rows) {
  const header = rows.findIndex((r) => clean((r || [])[1]) === 's.no' && clean((r || [])[2]) === 'bill no');
  if (header === -1) throw new Error('The "S.No / Bill No" header row was not found on the tab.');
  let total = -1;
  let lastNo = 0;
  let lastData = header;
  for (let i = header + 1; i < rows.length; i++) {
    const r = rows[i] || [];
    if (isTotal(r)) {
      total = i;
      break;
    }
    const n = Number(String(r[1] ?? '').trim());
    if (String(r[2] ?? '').trim() !== '' || (Number.isFinite(n) && n > 0)) {
      lastData = i;
      if (Number.isFinite(n) && n > lastNo) lastNo = n;
    }
  }
  const blank = (r) => (r || []).slice(1).every((v) => String(v ?? '').trim() === '');
  // A blank row left above Total (e.g. a new month's tab) is filled first.
  if (total !== -1 && lastData + 1 < total && blank(rows[lastData + 1])) {
    return { header, total, insertAt: lastData + 1, insert: false, hasTotal: true, sno: lastNo + 1 };
  }
  return {
    header, total, insertAt: total === -1 ? lastData + 1 : total, insert: total !== -1, hasTotal: total !== -1,
    sno: lastNo + 1,
  };
}

/**
 * The row to write with S.No [sno]: a bill date like "06/12" or
 * "06/12/2026" stays text instead of becoming a date.
 */
function rowFor(sno, cells) {
  const out = [sno, ...cells];
  if (typeof out[2] === 'string' && /^\d{1,2}\/\d{1,2}(\/\d{2,4})?$/.test(out[2])) out[2] = `'${out[2]}`;
  return out;
}

/**
 * Whether the row is already on the tab (a retry after a timeout): the
 * index of the matching row, or -1. [before] lines of the same bill look
 * exactly the same (two equal products), so the row is only there once
 * more than [before] matching rows are.
 */
function alreadyOnSheet(rows, kind, cells, before = 0) {
  const hits = [];
  rows.forEach((r, i) => {
    if (clean((r || [])[2]) !== '' && KINDS[kind].sameRow(r || [], cells)) hits.push(i);
  });
  return hits.length > before ? hits[before] : -1;
}

/**
 * Another product on a bill already on the tab goes right under the
 * bill's last row, with the bill's S.No: { insertAt, sno } or null.
 * Bill No is column C, brand E (the bill numbers are per brand).
 */
function placeUnderBill(rows, header, cells) {
  let last = -1;
  for (let i = header + 1; i < rows.length; i++) {
    const r = rows[i] || [];
    if (isTotal(r)) break;
    if (clean(r[2]) !== '' && clean(r[2]) === clean(cells[0]) && clean(r[4]) === clean(cells[2])) last = i;
  }
  if (last === -1) return null;
  const sno = Number(String((rows[last] || [])[1] ?? '').trim());
  return { insertAt: last + 1, sno: Number.isFinite(sno) && sno > 0 ? sno : '' };
}

/**
 * The row (index) a changed record is on, or -1. [on] is the row as it was
 * last written ({cells, heads}; without it, the new [cells] are looked for):
 * the saved [rowNo] when it still is that row (or at least that bill of
 * that brand / that scheme), otherwise wherever that row is now. Cells are
 * read under their headings (the team adds and moves columns).
 */
function findRow(rows, kind, cells, on, rowNo) {
  const { header, total } = placeRow(rows);
  const cols = cellColumns(kind, rows[header] || []);
  const was = Array.isArray(on?.cells) && on.cells.length === KINDS[kind].cells ? on.cells : cells;
  const same = (r, i) => cols[i] >= 0 && clean((r || [])[cols[i]]) === clean(was[i]);
  // Sale: bill, brand (and product, value). Scheme: receipt, scheme.
  const bill = (r) => clean(was[0]) !== '' && same(r, 0) && same(r, 2);
  const exact = (r) => bill(r) && (kind !== 'sale' || (same(r, 6) && num((r || [])[cols[3]]) === num(was[3])));
  const at = rowNo ? rowNo - 1 : -1;
  const inTable = (i) => i > header && (total === -1 || i < total);
  if (inTable(at) && exact(rows[at])) return at;
  const hits = rows.map((r, i) => (inTable(i) && exact(r) ? i : -1)).filter((i) => i >= 0);
  if (hits.length) return hits[0];
  return inTable(at) && bill(rows[at]) ? at : -1;
}

/** Added columns (indexes) a changed record filled before and does not any
 * more ([before]: their headings): to be emptied. */
function emptiedColumns(kind, headerRow, before, extras) {
  const now = new Set((extras || []).filter((x) => String(x?.value ?? '').trim() !== '').map((x) => norm(x.header)));
  const own = new Set(cellColumns(kind, headerRow));
  const gone = new Set((before || []).map(norm).filter((h) => h && !now.has(h)));
  return (headerRow || []).map((h, i) => (gone.has(norm(h)) && !own.has(i) ? i : -1)).filter((i) => i >= 0);
}

const col = (i) => String.fromCharCode(65 + i);

/**
 * Formula cells (A1 -> formula) that keep a tab's totals right once its
 * rows are sheet rows [first]..[last] and Total is on sheet row [totalRow].
 *  * sale: Total B = count, F = sale value; the top summary's
 *    "TOTAL SALES / ORDER" and "SALES ORDERS" values (the row under those
 *    headings); each "<name> <earn>" line under Total (name in Q) = that
 *    person's earn (T where Handle By, O, is the name).
 *  * scheme: Total F = sum of the Value column (F) (the rupee schemes; grams
 *    are text).
 */
function summaryCells(kind, rows, first, last, totalRow, shift = 1, cols = null) {
  const out = {};
  const at = (i, d) => colName(cols && cols[i] >= 0 ? cols[i] : d);
  if (kind === 'scheme') {
    const v = at(3, 5);
    out[`${v}${totalRow}`] = `=SUM(${v}${first}:${v}${last})`;
    return out;
  }
  // Handle By, Earn Value, and the "<name> <earn>" lines' name / earn
  // columns (under Incentive % and with GST value).
  const [H, E, N, V] = [at(12, 14), at(17, 19), at(14, 16), at(15, 17)];
  const [n, v] = [colIndex(N), colIndex(V)];
  // Orders are bills: a bill with three products (three rows) is one.
  out[`B${totalRow}`] = `=COUNTUNIQUE(C${first}:C${last})`;
  out[`F${totalRow}`] = `=SUM(F${first}:F${last})`;
  const top = Math.min(rows.length, first - 2);
  for (let i = 0; i < top; i++) {
    const r = rows[i] || [];
    r.forEach((v, j) => {
      const h = clean(v);
      if (h === 'total sales / order') out[`${col(j)}${i + 2}`] = `=SUM(F${first}:F${last})`;
      if (h === 'sales orders') out[`${col(j)}${i + 2}`] = `=COUNTUNIQUE(C${first}:C${last})`;
    });
  }
  // Rows under Total moved down by [shift] (1 when a row was inserted).
  for (let i = totalRow - shift; i < rows.length; i++) {
    const r = rows[i] || [];
    const name = String(r[n] ?? '').trim();
    const rowAt = i + 1 + shift;
    if (name && /^[A-Za-z][A-Za-z .]*$/.test(name) && String(r[v] ?? '').trim() !== '') {
      out[`${V}${rowAt}`] = `=SUMIF(${H}${first}:${H}${last},${N}${rowAt},${E}${first}:${E}${last})`;
    }
  }
  return out;
}

/** Title cells of a new month's sale tab: "<MONTH> MONTHLY SCORECARD" and
 * "1st Dec to 31st Dec 2026, Total Score". */
function titleCells(rows, month, year) {
  const out = {};
  const mon = MONTHS[month].slice(0, 3);
  const last = new Date(year, month + 1, 0).getDate();
  const sfx = last === 31 ? 'st' : 'th';
  for (let i = 0; i < Math.min(rows.length, 6); i++) {
    (rows[i] || []).forEach((v, j) => {
      const s = String(v ?? '');
      if (/monthly scorecard/i.test(s)) out[`${col(j)}${i + 1}`] = `${MONTHS[month].toUpperCase()} MONTHLY SCORECARD`;
      else if (/total score/i.test(s)) out[`${col(j)}${i + 1}`] = `1st ${mon} to ${last}${sfx} ${mon} ${year}, Total Score`;
    });
  }
  return out;
}

/**
 * On a month's sale tab, the scheme figures at the top follow that month's
 * scheme tab: "SCHEME CONVERSIONS" = one-time deposit grams, "MONTHLY
 * SCHEME" = monthly scheme value (the cell under each heading).
 */
function schemeLinkCells(rows, schemeTab) {
  const out = {};
  const ref = (colLetter) => `INDIRECT("'${schemeTab}'!${colLetter}4:${colLetter}2000")`;
  for (let i = 0; i < Math.min(rows.length, 14); i++) {
    (rows[i] || []).forEach((v, j) => {
      const h = clean(v);
      if (h === 'scheme conversions') {
        out[`${col(j)}${i + 2}`] = `=IFERROR(TEXT(SUMPRODUCT((${ref('E')}="One Time Deposit")*` +
          `IFERROR(VALUE(SUBSTITUTE(${ref('F')}," g","")),0)),"0.000")&" g","0.000 g")`;
      }
      if (h === 'monthly scheme') {
        out[`${col(j)}${i + 2}`] = `=IFERROR(SUMIF(${ref('E')},"Monthly*",${ref('F')}),0)`;
      }
    });
  }
  return out;
}

/** Points the month's sale tab (when it is one of the app's month tabs) at
 * the month's scheme tab. */
async function linkSchemes(c, month, year) {
  const meta = await c.request({ url: `${API}?fields=sheets.properties` });
  const name = KINDS.sale.tabName(month, year);
  const tab = (meta.data.sheets || []).map((x) => x.properties).find((t) => clean(t.title) === clean(name));
  if (!tab) return;
  const rows = await getRows(c, tab.title, 'T');
  await setCells(c, tab.title, schemeLinkCells(rows, KINDS.scheme.tabName(month, year)));
}

/** Column letter of 0-based index [i] (0 -> A, 26 -> AA). */
function colName(i) {
  let s = '';
  for (let n = i + 1; n > 0; n = Math.floor((n - 1) / 26)) s = String.fromCharCode(65 + ((n - 1) % 26)) + s;
  return s;
}
const colIndex = (letters) => [...letters].reduce((n, ch) => n * 26 + ch.charCodeAt(0) - 64, 0) - 1;

/**
 * The column of each of a record's cells: under its heading on [headerRow]
 * (the team may add or move columns), otherwise where the template has it
 * (C onwards) if that column is not another cell's.
 */
function cellColumns(kind, headerRow) {
  const heads = KINDS[kind].heads;
  const row = headerRow || [];
  const where = {};
  row.forEach((v, j) => {
    const h = norm(v);
    if (h && where[h] === undefined) where[h] = j;
  });
  const cols = heads.map((h) => where[norm(h)]);
  const taken = new Set(cols.filter((c) => c !== undefined));
  return cols.map((c, i) => {
    if (c !== undefined) return c;
    const d = 2 + i;
    if (taken.has(d) || norm(row[d])) return -1; // nowhere safe: left out
    taken.add(d);
    return d;
  });
}

/** A1 -> value for a record's row: S.No in B, each cell under its column. */
function rowWrites(rowNo, sno, cells, cols) {
  const vals = rowFor(sno, cells);
  const out = { [`B${rowNo}`]: vals[0] };
  cols.forEach((c, i) => {
    if (c >= 0) out[`${colName(c)}${rowNo}`] = vals[i + 1];
  });
  return out;
}

/**
 * Cells the team added headings for that the server can fill from the
 * record: Grams and Quantity. With a Grams column the app's own "Total
 * Grams" is not added again.
 */
function recordExtras(kind, rec, headerRow, extras) {
  if (kind !== 'sale') return extras || [];
  const heads = new Set((headerRow || []).map(norm));
  const out = [];
  const grams = Number(rec.totalGrams ?? rec.grams) || 0;
  if (heads.has('grams') && grams > 0) out.push({ header: 'Grams', value: `${grams.toFixed(3)}g` });
  if (heads.has('quantity')) out.push({ header: 'Quantity', value: Number(rec.quantity) > 0 ? Number(rec.quantity) : 1 });
  const skip = new Set(out.map((x) => norm(x.header)));
  if (heads.has('grams')) skip.add('totalgrams');
  return [...out, ...(extras || []).filter((x) => !skip.has(norm(x?.header)))];
}

/**
 * Columns for the cells after the sheet's own ([{header, value}]): a column
 * already headed with the same text on the header row, otherwise the next
 * free one after [lastCol]. Returns {cells: {colIndex: value}, headers:
 * {colIndex: header}} (headers = the ones to write).
 */
function extraColumns(headerRow, lastCol, extras, taken = []) {
  const row = headerRow || [];
  const used = new Set(taken);
  const found = {};
  let next = colIndex(lastCol) + 1;
  for (let i = 2; i < row.length; i++) {
    const h = norm(row[i]);
    if (!h) continue;
    if (found[h] === undefined && !used.has(i)) found[h] = i;
    next = Math.max(next, i + 1);
  }
  const cells = {};
  const headers = {};
  for (const x of extras || []) {
    const h = norm(x?.header);
    if (!h || x.value === undefined || x.value === null || String(x.value).trim() === '') continue;
    if (found[h] === undefined) {
      found[h] = next++;
      headers[found[h]] = String(x.header).trim();
    }
    cells[found[h]] = x.value;
  }
  return { cells, headers };
}

/** Photo links as extra cells: the first bill photo as a link, the product
 * photos' links one per line. */
function photoCells(links) {
  const bills = (links || []).filter((l) => /_Bill/.test(l.name || ''));
  const products = (links || []).filter((l) => /_ProductImage/.test(l.name || ''));
  const out = [];
  if (bills.length) out.push({ header: 'Bill Photo', value: `=HYPERLINK("${bills[0].url}","${bills[0].name}")` });
  // Each photo's name, one per line, each a link to it.
  if (products.length) out.push({ header: 'Product Photos', value: { links: products.map((l) => ({ name: l.name, url: l.url })) } });
  return out;
}

/** Writes [extras] on row [rowNo] of a tab, adding headings that are not there. */
async function writeExtras(c, kind, title, rowNo, extras) {
  if (!extras || !extras.length) return;
  const rows = await getRows(c, title, WIDE);
  const { header } = placeRow(rows);
  const hr = header + 1;
  const headerRow = rows[header] || [];
  // [rows] is used again below to style the table.
  const taken = cellColumns(kind, headerRow).filter((x) => x >= 0);
  const { cells, headers } = extraColumns(headerRow, KINDS[kind].lastCol, extras, taken);
  const need = Math.max(-1, ...Object.keys(cells).map(Number), ...Object.keys(headers).map(Number)) + 1;
  await growColumns(c, title, need);
  const set = {};
  const linked = {};
  for (const [i, h] of Object.entries(headers)) set[`${colName(Number(i))}${hr}`] = h;
  for (const [i, v] of Object.entries(cells)) {
    if (v && typeof v === 'object' && Array.isArray(v.links)) linked[i] = v.links;
    else set[`${colName(Number(i))}${rowNo}`] = v;
  }
  await setCells(c, title, set);
  const meta = await c.request({ url: `${API}?fields=sheets(properties(sheetId,title),merges)` });
  const sheet = (meta.data.sheets || []).find((x) => x.properties.title === title);
  if (!sheet) return;
  const sheetId = sheet.properties.sheetId;
  const req = Object.entries(linked).map(([i, links]) => linkCell(sheetId, rowNo - 1, Number(i), links));
  if (req.length) await batch(c, req);
  // The added columns look like the table: headings, banner, row borders.
  const headerAfter = { ...Object.fromEntries((headerRow || []).map((v, i) => [i, v])), ...headers };
  const lastExtra = Math.max(...Object.keys(headerAfter).filter((i) => String(headerAfter[i] ?? '').trim()).map(Number));
  const cols = cellColumns(kind, headerRow);
  const mainLast = Math.max(...cols);
  if (lastExtra > mainLast) {
    const p = placeRow(rows);
    const lastData = (p.hasTotal ? p.total : p.insertAt) - 1;
    const names = {};
    for (let i = mainLast + 1; i <= lastExtra; i++) names[i] = headerAfter[i];
    await batch(c, styleRequests(kind, sheetId, sheet.merges || [], header, Math.max(lastData, rowNo - 1), cols,
      mainLast, lastExtra, names));
  }
}

/** A cell of names, one per line, each a link (updateCells with link runs). */
function linkCell(sheetId, row, colI, links) {
  let text = '';
  const runs = [];
  links.forEach((l, k) => {
    if (k) text += String.fromCharCode(10);
    runs.push({ startIndex: text.length, format: { link: { uri: l.url } } });
    text += l.name || `Photo ${k + 1}`;
  });
  return {
    updateCells: {
      rows: [{ values: [{ userEnteredValue: { stringValue: text }, textFormatRuns: runs }] }],
      fields: 'userEnteredValue,textFormatRuns',
      start: { sheetId, rowIndex: row, columnIndex: colI },
    },
  };
}

const MONEY = new Set(['fullprice', 'fixedprice', 'depositvalue', 'withoutgst', 'earnvalue']);

/**
 * Requests that style the added columns [from+1 .. to] like the table: the
 * heading as the last heading of the sheet's own (colour, font, borders),
 * the banner above it widened over them, each data row as the row's
 * Product (or Scheme) cell, money columns in rupees, sensible widths.
 */
function styleRequests(kind, sheetId, merges, header, lastData, cols, from, to, names) {
  const range = (r0, r1, c0, c1) => ({ sheetId, startRowIndex: r0, endRowIndex: r1, startColumnIndex: c0, endColumnIndex: c1 });
  const out = [];
  const lastHead = cols[cols.length - 1];
  out.push({ copyPaste: { source: range(header, header + 1, lastHead, lastHead + 1),
    destination: range(header, header + 1, from + 1, to + 1), pasteType: 'PASTE_FORMAT' } });
  const banner = merges.find((m) => m.startRowIndex === header - 1 && m.endRowIndex === header &&
    m.startColumnIndex <= 1 && m.endColumnIndex > 1);
  if (banner && banner.endColumnIndex < to + 1) {
    out.push({ unmergeCells: { range: range(header - 1, header, banner.startColumnIndex, banner.endColumnIndex) } });
    out.push({ copyPaste: { source: range(header - 1, header, banner.endColumnIndex - 1, banner.endColumnIndex),
      destination: range(header - 1, header, banner.endColumnIndex, to + 1), pasteType: 'PASTE_FORMAT' } });
    out.push({ mergeCells: { range: range(header - 1, header, banner.startColumnIndex, to + 1), mergeType: 'MERGE_ALL' } });
  }
  if (lastData > header) {
    // The last column of the table's own has the row borders.
    const src = lastHead;
    // Each row as the same row's last cell (the team styles rows their way).
    out.push({ copyPaste: { source: range(header + 1, lastData + 1, src, src + 1),
      destination: range(header + 1, lastData + 1, from + 1, to + 1), pasteType: 'PASTE_FORMAT' } });
    for (let i = from + 1; i <= to; i++) {
      const n = norm(names[i]);
      const fmt = { horizontalAlignment: 'CENTER', verticalAlignment: 'MIDDLE',
        wrapStrategy: n.includes('photo') ? 'WRAP' : 'OVERFLOW_CELL' };
      // Rupees, a percent, or plain (cleared: the copied cell may be rupees).
      if (MONEY.has(n)) fmt.numberFormat = { type: 'CURRENCY', pattern: '₹#,##0.00' };
      else if (n.startsWith('paid') || n.includes('%')) fmt.numberFormat = { type: 'PERCENT', pattern: '0%' };
      out.push({ repeatCell: { range: range(header + 1, lastData + 1, i, i + 1), cell: { userEnteredFormat: fmt },
        fields: 'userEnteredFormat(horizontalAlignment,verticalAlignment,wrapStrategy,numberFormat)' } });
    }
  }
  for (let i = from + 1; i <= to; i++) {
    const n = norm(names[i]);
    out.push({ updateDimensionProperties: { range: { sheetId, dimension: 'COLUMNS', startIndex: i, endIndex: i + 1 },
      properties: { pixelSize: n.includes('photo') ? 190 : 130 }, fields: 'pixelSize' } });
  }
  return out;
}

/**
 * The Handle By dropdown's name for [name] ("Gokulakrishnan" -> "Gokul"),
 * so the row passes the column's check and the per-person earn lines count
 * it: an option that starts the name, or that the name starts. [name] as it
 * is when nothing matches.
 */
function dropdownName(name, options) {
  const n = clean(name);
  if (!n || !options || !options.length) return name;
  const hit = options.find((o) => clean(o) === n) ||
    options.filter((o) => clean(o) && (n.startsWith(clean(o)) || clean(o).startsWith(n)))
      .sort((a, b) => String(b).length - String(a).length)[0];
  return hit ? String(hit) : name;
}

/** The dropdown choices of a cell (0-based row / column), or []. */
async function dropdownOf(c, title, row, colI) {
  if (colI < 0) return [];
  const a1 = `${colName(colI)}${row + 1}`;
  const res = await c.request({
    url: `${API}?ranges=${encodeURIComponent(`'${title}'!${a1}`)}&fields=sheets(data(rowData(values(dataValidation))))`,
  });
  const dv = res.data.sheets?.[0]?.data?.[0]?.rowData?.[0]?.values?.[0]?.dataValidation;
  return (dv?.condition?.type === 'ONE_OF_LIST' ? dv.condition.values || [] : []).map((v) => v.userEnteredValue);
}

/** ₹ format on a row's money cells (without GST value, Earn Value). */
async function moneyFormat(c, sheetId, rowNo, cols) {
  const req = [16, 17].map((i) => cols[i]).filter((x) => x >= 0).map((x) => ({
    repeatCell: {
      range: { sheetId, startRowIndex: rowNo - 1, endRowIndex: rowNo, startColumnIndex: x, endColumnIndex: x + 1 },
      cell: { userEnteredFormat: { numberFormat: { type: 'CURRENCY', pattern: '"₹"#,##0.00' } } },
      fields: 'userEnteredFormat.numberFormat',
    },
  }));
  if (req.length) await batch(c, req);
}

/** The sale's cells with Handle By as the column's dropdown has it. */
async function withHandler(c, kind, title, rowNo, cells, cols, fullName) {
  if (kind !== 'sale' || cols[12] < 0) return cells;
  const opts = await dropdownOf(c, title, rowNo - 1, cols[12]).catch(() => []);
  const out = [...cells];
  out[12] = handlerName(out[12], fullName, opts);
  return out;
}

/** The first name, or any other word of the full name, the dropdown has. */
function handlerName(first, fullName, opts) {
  for (const w of [first, ...String(fullName || '').split(/\s+/)]) {
    const hit = dropdownName(w, opts);
    if (opts.map(clean).includes(clean(hit))) return hit;
  }
  return first;
}

/** Adds columns to the tab so it has at least [count]. */
async function growColumns(c, title, count) {
  if (count <= 0) return;
  const meta = await c.request({ url: `${API}?fields=sheets.properties` });
  const t = (meta.data.sheets || []).map((x) => x.properties).find((x) => x.title === title);
  const have = t?.gridProperties?.columnCount ?? 0;
  if (!t || have >= count) return;
  await batch(c, [{ appendDimension: { sheetId: t.sheetId, dimension: 'COLUMNS', length: count - have } }]);
}

async function getRows(c, title, lastCol) {
  const range = encodeURIComponent(`'${title}'!A1:${lastCol}2000`);
  const res = await c.request({ url: `${API}/values/${range}?valueRenderOption=FORMATTED_VALUE` });
  return res.data.values || [];
}

async function setCells(c, title, cells) {
  const data = Object.entries(cells).map(([a1, v]) => ({ range: `'${title}'!${a1}`, values: [[v]] }));
  if (!data.length) return;
  await c.request({
    url: `${API}/values:batchUpdate`,
    method: 'POST',
    data: { valueInputOption: 'USER_ENTERED', data },
  });
}

async function batch(c, requests) {
  return c.request({ url: `${API}:batchUpdate`, method: 'POST', data: { requests } });
}

/** The month's tab for [kind] ({title, sheetId}), made from the template the
 * first time. */
async function monthTab(c, kind, month, year) {
  const k = KINDS[kind];
  const meta = await c.request({ url: `${API}?fields=sheets.properties` });
  const tabs = (meta.data.sheets || []).map((s) => s.properties);
  const template = tabs.find((t) => t.sheetId === k.templateGid);
  if (!template) throw new Error(`The ${kind === 'sale' ? 'Team Score' : 'scheme'} tab was not found.`);
  const name = k.tabName(month, year);
  const existing = tabs.find((t) => clean(t.title) === clean(name));
  if (existing) return existing;

  // The Team Score tab is the month its title names.
  if (kind === 'sale') {
    const head = await getRows(c, template.title, 'T');
    const title = head.slice(0, 4).flat().join(' ').toUpperCase();
    if (title.includes(`${MONTHS[month].toUpperCase()} MONTHLY SCORECARD`)) return template;
  }

  const res = await batch(c, [{
    duplicateSheet: { sourceSheetId: template.sheetId, newSheetName: name, insertSheetIndex: template.index },
  }]);
  const made = res.data.replies[0].duplicateSheet.properties;
  // Clear the copied rows: keep the header, one blank row (with the rows'
  // look, for the first entry) and the Total row.
  const rows = await getRows(c, made.title, k.lastCol);
  const p = placeRow(rows);
  const firstData = p.header + 1;
  const end = p.hasTotal ? p.total : p.insertAt;
  if (end > firstData + 1) {
    await batch(c, [{
      deleteDimension: { range: { sheetId: made.sheetId, dimension: 'ROWS', startIndex: firstData + 1, endIndex: end } },
    }]);
  }
  if (end > firstData) {
    const r = firstData + 1;
    await c.request({
      url: `${API}/values/${encodeURIComponent(`'${made.title}'!B${r}:${k.lastCol}${r}`)}:clear`,
      method: 'POST',
      data: {},
    });
  }
  if (kind === 'sale') await setCells(c, made.title, titleCells(rows, month, year));
  return made;
}

async function appendRow(kind, rec) {
  const k = KINDS[kind];
  const cells = Array.isArray(rec.sheetCells) ? rec.sheetCells : [];
  if (cells.length !== k.cells) throw new Error('The record has no sheet row.');
  const when = new Date(rec.billDate || rec.date || Date.now());
  const c = await client();
  const tab = await monthTab(c, kind, when.getMonth(), when.getFullYear());
  const rows = await getRows(c, tab.title, WIDE);
  const dup = alreadyOnSheet(rows, kind, cells, rec._sameBefore || 0);
  if (dup !== -1) return { tab: tab.title, row: dup + 1 };
  const placed = placeRow(rows);
  const { header, total, hasTotal } = placed;
  let { insertAt, insert, sno } = placed;
  // Another product on a bill already there: under the bill's rows.
  const under = kind === 'sale' ? placeUnderBill(rows, header, cells) : null;
  if (under && (total === -1 || under.insertAt < total) && under.insertAt < insertAt) {
    ({ insertAt, sno } = under);
    insert = true;
  } else if (under) {
    sno = under.sno;
  }
  if (insert) {
    await batch(c, [{
      insertDimension: {
        range: { sheetId: tab.sheetId, dimension: 'ROWS', startIndex: insertAt, endIndex: insertAt + 1 },
        inheritFromBefore: insertAt > header + 1,
      },
    }]);
  }
  const rowNo = insertAt + 1;
  const headerRow = rows[header] || [];
  const cols = cellColumns(kind, headerRow);
  await setCells(c, tab.title, rowWrites(rowNo, sno, await withHandler(c, kind, tab.title, rowNo, cells, cols, rec.handledByName), cols));
  if (kind === 'sale') await moneyFormat(c, tab.sheetId, rowNo, cols);
  if (insert && rec._shifted) await rec._shifted(tab.title, rowNo);
  if (hasTotal) {
    const totalRow = insert ? total + 2 : total + 1;
    await setCells(c, tab.title, summaryCells(kind, rows, header + 2, totalRow - 1, totalRow, insert ? 1 : 0, cols));
    if (kind === 'scheme') {
      // The rupee total (the template's cell is formatted for grams).
      await batch(c, [{
        repeatCell: {
          range: { sheetId: tab.sheetId, startRowIndex: totalRow - 1, endRowIndex: totalRow, startColumnIndex: 5, endColumnIndex: 6 },
          cell: { userEnteredFormat: { numberFormat: { type: 'NUMBER', pattern: '"₹"#,##,##0' } } },
          fields: 'userEnteredFormat.numberFormat',
        },
      }]);
    }
  }
  await linkSchemes(c, when.getMonth(), when.getFullYear());
  const extras = recordExtras(kind, rec, headerRow,
    [...(Array.isArray(rec.extraCells) ? rec.extraCells : []), ...photoCells(rec.photoLinks)]);
  await writeExtras(c, kind, tab.title, rowNo, extras);
  return { tab: tab.title, row: rowNo };
}

/**
 * Rewrites a record's row that is already on the sheet (after "Customer
 * received it" or an edit), its S.No kept. A changed bill number, product
 * or value is found by the row as it was (rec.sheetOn); a record dated in
 * another month now moves to that month's tab.
 */
async function updateRow(kind, rec) {
  const k = KINDS[kind];
  const cells = Array.isArray(rec.sheetCells) ? rec.sheetCells : [];
  if (cells.length !== k.cells) throw new Error('The record has no sheet row.');
  const title = rec.sheetTab;
  if (!title) return appendRow(kind, rec);
  const c = await client();
  const when = new Date(rec.billDate || rec.date || Date.now());
  const month = await monthTab(c, kind, when.getMonth(), when.getFullYear());
  if (clean(month.title) !== clean(title)) {
    // On the new month's tab first: if that fails the old row is still there.
    const moved = await appendRow(kind, rec);
    await removeRow(c, kind, title, rec);
    return moved;
  }
  const rows = await getRows(c, title, WIDE);
  let at = findRow(rows, kind, cells, rec.sheetOn, rec.sheetRow);
  // Rewritten before, but not recorded (a time-out): the row is the new one.
  if (at === -1) at = findRow(rows, kind, cells, null, rec.sheetRow);
  if (at === -1) return appendRow(kind, rec); // not there (any more): add it
  const rowNo = at + 1;
  const headerRow = rows[placeRow(rows).header] || [];
  const cols = cellColumns(kind, headerRow);
  await setCells(c, title, rowWrites(rowNo, (rows[at] || [])[1] ?? '', await withHandler(c, kind, title, rowNo, cells, cols, rec.handledByName), cols));
  if (kind === 'sale') {
    const meta = await c.request({ url: `${API}?fields=sheets.properties` });
    const t = (meta.data.sheets || []).map((x) => x.properties).find((x) => x.title === title);
    if (t) await moneyFormat(c, t.sheetId, rowNo, cols);
  }
  const extras = recordExtras(kind, rec, headerRow, Array.isArray(rec.extraCells) ? rec.extraCells : []);
  await setCells(c, title, Object.fromEntries(
    emptiedColumns(kind, headerRow, rec.sheetOn?.heads, extras).map((i) => [`${colName(i)}${rowNo}`, ''])));
  await writeExtras(c, kind, title, rowNo, extras);
  return { tab: title, row: rowNo };
}

/** Takes a record's row off the tab it moved away from (nothing when it is
 * not there). The tab's last row is emptied instead, so its formulas keep
 * a row to cover. */
async function removeRow(c, kind, title, rec) {
  const meta = await c.request({ url: `${API}?fields=sheets.properties` });
  const tab = (meta.data.sheets || []).map((x) => x.properties).find((x) => x.title === title);
  if (!tab) return;
  const rows = await getRows(c, title, WIDE);
  const at = findRow(rows, kind, rec.sheetCells, rec.sheetOn, rec.sheetRow);
  if (at === -1) return;
  const { header, total, insertAt } = placeRow(rows);
  if ((total === -1 ? insertAt : total) - header - 1 <= 1) {
    await clearRow(kind, title, at + 1);
    return;
  }
  await batch(c, [{
    deleteDimension: { range: { sheetId: tab.sheetId, dimension: 'ROWS', startIndex: at, endIndex: at + 1 } },
  }]);
  if (rec._removed) await rec._removed(title, at + 1);
}

async function clearRow(kind, title, row) {
  const c = await client();
  await c.request({
    url: `${API}/values/${encodeURIComponent(`'${title}'!B${row}:BZ${row}`)}:clear`,
    method: 'POST',
    data: {},
  });
}

function reason(e) {
  const status = e?.response?.status;
  const msg = e?.response?.data?.error?.message || e?.message || String(e);
  if (status === 403) return 'The sheet is not shared with the app yet (or the Sheets API is off).';
  if (status === 404) return 'The sheet was not found.';
  return String(msg).slice(0, 200);
}

function trigger(collection, kind) {
  return onDocumentWritten(
    { document: `${collection}/{id}`, region: 'asia-south1', maxInstances: 1, concurrency: 1 },
    async (event) => {
      const after = event.data?.after;
      if (!after?.exists) return;
      const waits = (s) => ['pending', 'retry', 'update'].includes(s || 'pending');
      if (!waits(after.data().sheetStatus)) return;
      const ref = after.ref;
      // Claim it so a second run does not add it twice.
      const claimed = await getFirestore().runTransaction(async (tx) => {
        const now = (await tx.get(ref)).data();
        if (!now || !waits(now.sheetStatus)) return null;
        tx.update(ref, { sheetStatus: 'sending' });
        return now;
      });
      if (!claimed) return;
      // The record as it is now: it may have changed since this event.
      const rec = claimed;
      // The incentive is always the server's: a figure changed on a phone
      // never reaches the sheet (functions/incentive.js).
      const checked = withServerIncentive(kind, rec);
      Object.assign(rec, checked.rec);
      if (Object.keys(checked.fix).length) {
        console.warn(`${kind} ${event.params.id}: incentive corrected by the server`, Object.keys(checked.fix));
        await ref.update(checked.fix);
      }
      try {
        if (kind === 'sale' && rec.billKey && (rec.lineNo || 1) > 1) {
          // Earlier products of the bill that look exactly the same.
          const same = await getFirestore().collection(collection).where('billKey', '==', rec.billKey).get();
          const mine = JSON.stringify(rec.sheetCells || []);
          rec._sameBefore = same.docs.filter((d) => d.id !== after.id && (d.data().lineNo || 1) < rec.lineNo &&
            JSON.stringify(d.data().sheetCells || []) === mine).length;
        }
        // Rows put between others push the rows under them down by one:
        // move the rows saved on those records too (photo links use them).
        const shift = async (tab, row, by) => {
          const db = getFirestore();
          const on = await db.collection(collection).where('sheetTab', '==', tab).get();
          const w = db.batch();
          let n = 0;
          for (const d of on.docs) {
            const x = d.data();
            if (d.id !== after.id && typeof x.sheetRow === 'number' && x.sheetRow >= row) {
              w.update(d.ref, { sheetRow: x.sheetRow + by });
              n++;
            }
          }
          if (n) await w.commit();
        };
        rec._shifted = (tab, row) => shift(tab, row, 1);
        // A row taken off a tab (the record moved to another month).
        rec._removed = (tab, row) => shift(tab, row, -1);
        const { tab, row } = rec.sheetTab ? await updateRow(kind, rec) : await appendRow(kind, rec);
        // A check from tools/instant_sale_smoke.mjs: empty the row again (the
        // next real entry fills the blank row).
        if (rec.smokeTest === true) await clearRow(kind, tab, row);
        const now = await getFirestore().runTransaction(async (tx) => {
          const x = (await tx.get(ref)).data();
          if (!x) return {}; // removed meanwhile
          tx.update(ref, {
            // Changed again while this ran: the row is written once more.
            sheetStatus: x.sheetStatus === 'sending' ? 'added' : 'update',
            sheetTab: tab, sheetRow: row, sheetError: '', sheetAddedAt: new Date().toISOString(),
            // The row as it is on the sheet, to find it after the next edit.
            sheetOn: { cells: rec.sheetCells, heads: (rec.extraCells || []).map((e) => String(e?.header ?? '')) },
          });
          return x;
        });
        // Photos that reached Drive while the row was being added.
        if (rec.smokeTest !== true && (now.photoLinks || []).length && !(rec.photoLinks || []).length) {
          await writeExtras(await client(), kind, tab, row, photoCells(now.photoLinks));
        }
      } catch (e) {
        console.error(`${kind} to sheet`, event.params.id, e?.response?.data || e);
        await ref.update({ sheetStatus: 'failed', sheetError: reason(e) });
      }
    },
  );
}

exports.instantSaleToSheet = trigger('instant_sales', 'sale');
exports.schemeSaleToSheet = trigger('scheme_sales', 'scheme');

exports.writePhotoLinks = async (title, row, links) => writeExtras(await client(), 'sale', title, row, photoCells(links));
exports._test = {
  placeRow, placeUnderBill, alreadyOnSheet, reason, rowFor, summaryCells, titleCells, schemeLinkCells, extraColumns, photoCells, colName,
  cellColumns, rowWrites, recordExtras, findRow, emptiedColumns, appendRow, updateRow, dropdownName, handlerName, styleRequests, linkCell,
};
