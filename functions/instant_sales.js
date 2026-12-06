// Instant Sale: a sale saved in the app (instant_sales/{id}) is added as a
// row on the "Team Score" tab of the online team's sale sheet, just above
// its "Total" row (so the sheet's totals take it in), with the next S.No.
// The app works the row out (sheetCells: Bill No … Earn Value); this only
// places it. The sale's sheetStatus becomes 'added' (with the row number) or
// 'failed' (with the reason), and the app's "Try again" sets it to 'retry'.
//
// The sheet must be shared (Editor) with this function's service account,
// and the Google Sheets API must be on for the project.
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { getFirestore } = require('firebase-admin/firestore');
const { GoogleAuth } = require('google-auth-library');

const SHEET_ID = '1pXI4Ky2QSekEPefqIltEiEpBIKt3WEfkIh6SazuCaEw';
const TAB_GID = 0; // "Team Score"
const API = `https://sheets.googleapis.com/v4/spreadsheets/${SHEET_ID}`;

let _client;
async function client() {
  if (!_client) {
    _client = await new GoogleAuth({ scopes: ['https://www.googleapis.com/auth/spreadsheets'] }).getClient();
  }
  return _client;
}

const clean = (v) => String(v ?? '').trim().toLowerCase();

/**
 * Where a new sale goes on a tab's rows (as the Sheets API returns them,
 * row 0 = sheet row 1): the index of the "Total" row under the sale table
 * (the new row is put there, pushing Total down), and the next S.No.
 * Columns: A blank, B S.No, C Bill No, D Bill Date, E Brand, …
 */
function placeRow(rows) {
  const header = rows.findIndex((r) => clean(r[1]) === 's.no' && clean(r[2]) === 'bill no');
  if (header === -1) throw new Error('The "S.No / Bill No" header row was not found on the Team Score tab.');
  let total = -1;
  let lastNo = 0;
  let lastData = header;
  for (let i = header + 1; i < rows.length; i++) {
    const r = rows[i] || [];
    if (clean(r[4]) === 'total' || clean(r[3]) === 'total' || clean(r[2]) === 'total') {
      total = i;
      break;
    }
    const n = Number(String(r[1] ?? '').trim());
    if (String(r[2] ?? '').trim() !== '' || Number.isFinite(n) && n > 0) {
      lastData = i;
      if (Number.isFinite(n) && n > lastNo) lastNo = n;
    }
  }
  return { header, insertAt: total === -1 ? lastData + 1 : total, hasTotal: total !== -1, sno: lastNo + 1 };
}

/**
 * The row to write for a sale with S.No [sno]: the bill date stays text
 * ("06/12", as typed on the sheet) instead of becoming a date.
 */
function rowFor(sno, cells) {
  const out = [sno, ...cells];
  if (typeof out[2] === 'string' && /^\d{1,2}\/\d{1,2}$/.test(out[2])) out[2] = `'${out[2]}`;
  return out;
}

/**
 * The Total row's count (column B) and sale value sum (column F), covering
 * every sale row (sheet rows [first]..[last]).
 */
function totalCells(first, last) {
  return { b: `=COUNTA(C${first}:C${last})`, f: `=SUM(F${first}:F${last})` };
}

/** Whether a bill is already on the tab (same bill number and brand). */
function alreadyOnSheet(rows, billNo, brand) {
  return rows.findIndex((r) => clean(r[2]) === clean(billNo) && clean(r[2]) !== '' && clean(r[4]) === clean(brand));
}

async function tabTitle(c) {
  const res = await c.request({ url: `${API}?fields=sheets.properties` });
  const tab = (res.data.sheets || []).find((s) => s.properties.sheetId === TAB_GID);
  if (!tab) throw new Error('The Team Score tab was not found.');
  return tab.properties.title;
}

async function appendSale(sale) {
  const cells = Array.isArray(sale.sheetCells) ? sale.sheetCells : [];
  if (cells.length !== 18) throw new Error('The sale has no sheet row.');
  const c = await client();
  const title = await tabTitle(c);
  const range = encodeURIComponent(`'${title}'!A1:T2000`);
  const res = await c.request({ url: `${API}/values/${range}?valueRenderOption=FORMATTED_VALUE` });
  const rows = res.data.values || [];
  const dup = alreadyOnSheet(rows, cells[0], cells[2]);
  if (dup !== -1) return dup + 1; // already there (e.g. a retry after a timeout)
  const { header, insertAt, hasTotal, sno } = placeRow(rows);
  if (hasTotal) {
    await c.request({
      url: `${API}:batchUpdate`,
      method: 'POST',
      data: {
        requests: [{
          insertDimension: {
            range: { sheetId: TAB_GID, dimension: 'ROWS', startIndex: insertAt, endIndex: insertAt + 1 },
            inheritFromBefore: true,
          },
        }],
      },
    });
  }
  const rowNo = insertAt + 1;
  const target = encodeURIComponent(`'${title}'!B${rowNo}:T${rowNo}`);
  await c.request({
    url: `${API}/values/${target}?valueInputOption=USER_ENTERED`,
    method: 'PUT',
    data: { values: [rowFor(sno, cells)] },
  });
  if (hasTotal) {
    // Total now sits one row lower; make it count every sale row.
    const totalRow = rowNo + 1;
    const t = totalCells(header + 2, rowNo);
    await c.request({
      url: `${API}/values:batchUpdate`,
      method: 'POST',
      data: {
        valueInputOption: 'USER_ENTERED',
        data: [
          { range: `'${title}'!B${totalRow}`, values: [[t.b]] },
          { range: `'${title}'!F${totalRow}`, values: [[t.f]] },
        ],
      },
    });
  }
  return rowNo;
}

function reason(e) {
  const status = e?.response?.status;
  const msg = e?.response?.data?.error?.message || e?.message || String(e);
  if (status === 403) return 'The sheet is not shared with the app yet (or the Sheets API is off).';
  if (status === 404) return 'The sheet was not found.';
  return String(msg).slice(0, 200);
}

exports.instantSaleToSheet = onDocumentWritten(
  { document: 'instant_sales/{id}', region: 'asia-south1', maxInstances: 1, concurrency: 1 },
  async (event) => {
    const after = event.data?.after;
    if (!after?.exists) return;
    const sale = after.data();
    const status = sale.sheetStatus || 'pending';
    if (status !== 'pending' && status !== 'retry') return;
    const ref = after.ref;
    // Claim it so a second run does not add it twice.
    const claimed = await getFirestore().runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const s = snap.data()?.sheetStatus || 'pending';
      if (s !== 'pending' && s !== 'retry') return false;
      tx.update(ref, { sheetStatus: 'sending' });
      return true;
    });
    if (!claimed) return;
    try {
      const row = await appendSale(sale);
      await ref.update({ sheetStatus: 'added', sheetRow: row, sheetError: '', sheetAddedAt: new Date().toISOString() });
    } catch (e) {
      console.error('Instant sale to sheet', event.params.id, e?.response?.data || e);
      await ref.update({ sheetStatus: 'failed', sheetError: reason(e) });
    }
  },
);

exports._test = { placeRow, alreadyOnSheet, reason, rowFor, totalCells };
