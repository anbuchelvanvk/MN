/**
 * The incentive of an Instant Sale or a scheme joining, worked out on the
 * server from the record's own answers. The app shows the same numbers
 * (lib/models/instant_sale_model.dart: incentivePct / earn / incentiveText),
 * but the sheet and the saved record always take the server's figures, so
 * an incentive typed or changed on a phone never reaches the sheet.
 *
 * Keep this in step with the Dart model; functions/incentive_test.mjs checks
 * both give the same answer for the same sale.
 */

const WITHOUT_GST = 0.97;
const KINDS = new Set(['regular', 'coin', 'offer', 'price', 'reference']);
const SILVER_TYPES = new Set(['jewellery', 'articles']);
const ONE_TIME_DEPOSIT = 'One Time Deposit';

const s = (v, d = '') => (v === undefined || v === null ? d : String(v));
const n = (v) => {
  if (typeof v === 'number') return Number.isFinite(v) ? v : 0;
  const t = s(v).trim();
  if (!/^[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?$/.test(t)) return 0;
  return Number(t);
};
// Half away from zero, like Dart's round().
const round = (x) => (x < 0 ? -Math.round(-x) : Math.round(x));
const round2 = (x) => round(x * 100) / 100;

function pctNum(v) {
  const t = s(v).replace(/%/g, '').replace(/,/g, '').trim();
  if (!/^[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?$/.test(t)) return null;
  return Number(t);
}

function goldLevel(actual, bill) {
  const a = pctNum(actual);
  const b = pctNum(bill);
  if (a === null || b === null || a <= 0) return null;
  const cut = round((a - b) * 1000) / 1000;
  if (cut <= 0) return 'full';
  if (cut <= 3) return 'changed';
  if (cut <= 4.5) return 'more';
  return 'marginal';
}

function incentiveFor({ isOffer, isCoin, saleType, vaLevel, coinTag, readyStock, delivered }) {
  const oneToOne = saleType === 'One to one';
  if (isOffer) return oneToOne ? 0.15 : 0.05;
  if (isCoin) {
    if (coinTag === '2') return 0.15;
    if (coinTag === '1.5') return 0.05;
    return 0;
  }
  if (!oneToOne) return readyStock ? 0.15 : (delivered ? 0.5 : 0);
  switch (vaLevel) {
    case 'full': return 0.5;
    case 'changed': return 0.35;
    case 'more': return 0.15;
    case 'reference': return 0.15;
    default: return 0;
  }
}

function pctText(p) {
  return `${p.toFixed(2)}%`;
}

/** Incentive % (null: none), per-gram rate (null: not per gram), earn and the sheet's text for a sale. */
function saleIncentive(r) {
  const kind = s(r.kind);
  const vaLevel = s(r.vaLevel, 'full');
  const coinTag = s(r.coinTag, '2');
  const making = s(r.making);
  const actualVa = s(r.actualVa);
  const metal = s(r.metal, 'Gold');
  const isGold = metal === 'Gold';
  const isScheme = r.isScheme === true;
  const saleType = s(r.saleType, 'One to one');
  const detail = s(r.detail, 'Ready Stock');
  const delivered = r.delivered === true;
  const saleValue = n(r.saleValue);
  const fixedPrice = n(r.fixedPrice);
  const silverType = s(r.silverType);
  const quantity = Math.max(1, Math.trunc(n(r.quantity)));
  const totalGrams = r.weightMode === 'quantity'
    ? round(n(r.gramsEach) * quantity * 1000) / 1000
    : n(r.grams);

  const saleKind = KINDS.has(kind) ? kind
    : vaLevel === 'reference' ? 'reference'
      : r.isOffer === true ? 'offer'
        : r.isCoin === true ? 'coin'
          : 'regular';
  const atFixedPrice = fixedPrice > 0 && saleValue >= fixedPrice;
  const isSilverRule = !isGold && SILVER_TYPES.has(silverType) && saleKind !== 'price' && !isScheme;
  const paidShare = fixedPrice > 0 ? saleValue / fixedPrice : null;
  const band = paidShare === null ? 'low'
    : paidShare >= 1 - 1e-9 ? 'full'
      : paidShare >= 0.8 - 1e-9 ? 'mid' : 'low';
  const silverOneToOne = saleType === 'One to one' || detail !== 'Ready Stock';

  let perGram = null;
  if (isSilverRule && silverType === 'jewellery') {
    if (silverOneToOne) perGram = band === 'full' ? 20 : (band === 'mid' ? 5 : 0);
    else perGram = band !== 'full' ? 0 : (saleKind === 'coin' ? 0.25 : 5);
  }

  let effectiveVaLevel;
  if (saleKind === 'reference') effectiveVaLevel = 'reference';
  else if (isGold && saleKind === 'regular' && actualVa.trim()) effectiveVaLevel = goldLevel(actualVa, making) ?? vaLevel;
  else effectiveVaLevel = vaLevel === 'reference' ? 'full' : vaLevel;

  let effectiveCoinTag = coinTag;
  if (isGold) {
    const v = pctNum(making);
    if (v !== null) effectiveCoinTag = v >= 2 ? '2' : (v >= 1.5 ? '1.5' : 'below');
  }

  let pct;
  if (isScheme) pct = null;
  else if (isSilverRule) {
    pct = silverType === 'articles'
      ? (silverOneToOne ? (band === 'full' ? 1.5 : (band === 'mid' ? 0.75 : 0)) : (band === 'full' ? 0.25 : 0))
      : null;
  } else if (saleKind === 'price') pct = atFixedPrice ? (r.priceOffer === true ? 0.15 : 1.5) : 0;
  else if (saleKind === 'reference') pct = 0.15;
  else {
    pct = incentiveFor({
      isOffer: saleKind === 'offer',
      isCoin: saleKind === 'coin',
      saleType,
      vaLevel: effectiveVaLevel,
      coinTag: effectiveCoinTag,
      readyStock: detail === 'Ready Stock',
      delivered,
    });
  }

  const withoutGst = round2(saleValue * WITHOUT_GST);
  let earn;
  if (perGram !== null) earn = Math.floor(perGram * totalGrams + 1e-9);
  else if (pct === null) earn = 0;
  else earn = Math.floor(withoutGst * pct / 100 + 1e-9);

  let text;
  if (isScheme) text = '';
  else if (perGram !== null) text = `₹${Number.isInteger(perGram) ? perGram : perGram} / g`;
  else text = pctText(pct ?? 0);

  return { incentivePct: pct, earn, incentiveText: text, withoutGst, isScheme };
}

/** A scheme joining: 5% first time, 2.5% otherwise, on the amount without GST. */
function schemeIncentive(r) {
  const value = s(r.scheme, ONE_TIME_DEPOSIT) === ONE_TIME_DEPOSIT ? n(r.depositValue) : n(r.amount);
  const withoutGst = round2(value * WITHOUT_GST);
  const incentivePct = r.firstTime === true ? 5 : 2.5;
  const earn = Math.floor(withoutGst * incentivePct / 100 + 1e-9);
  return { incentivePct, earn, incentiveText: pctText(incentivePct), withoutGst };
}

// Sale sheet row (columns C to T): ... incentive [14], sale value [15],
// without GST [16], earn [17].
const SALE_CELL = { text: 14, value: 15, withoutGst: 16, earn: 17 };

/**
 * The record with the server's incentive in its fields, sheet row and extra
 * cells, and the fields to save back when the phone's figures differed.
 */
function withServerIncentive(kind, rec) {
  const out = { ...rec };
  const fix = {};
  if (kind === 'sale') {
    const v = saleIncentive(rec);
    if (Array.isArray(rec.sheetCells) && rec.sheetCells.length === 18) {
      const cells = [...rec.sheetCells];
      cells[SALE_CELL.text] = v.incentiveText;
      cells[SALE_CELL.value] = n(rec.saleValue);
      cells[SALE_CELL.withoutGst] = v.withoutGst;
      cells[SALE_CELL.earn] = v.isScheme ? '' : v.earn;
      out.sheetCells = cells;
      if (JSON.stringify(cells) !== JSON.stringify(rec.sheetCells)) fix.sheetCells = cells;
    }
    if ((rec.incentivePct ?? null) !== v.incentivePct) fix.incentivePct = v.incentivePct;
    if (n(rec.earn) !== v.earn) fix.earn = v.earn;
    out.incentivePct = v.incentivePct;
    out.earn = v.earn;
  } else {
    const v = schemeIncentive(rec);
    const extras = Array.isArray(rec.extraCells) ? rec.extraCells : [];
    const patched = extras.map((x) => {
      if (!x || typeof x !== 'object') return x;
      if (x.header === 'Without GST') return { ...x, value: v.withoutGst };
      if (x.header === 'Incentive') return { ...x, value: v.incentiveText };
      if (x.header === 'Earn Value') return { ...x, value: v.earn };
      return x;
    });
    out.extraCells = patched;
    if (JSON.stringify(patched) !== JSON.stringify(extras)) fix.extraCells = patched;
    if (n(rec.incentivePct) !== v.incentivePct) fix.incentivePct = v.incentivePct;
    if (n(rec.earn) !== v.earn) fix.earn = v.earn;
    out.incentivePct = v.incentivePct;
    out.earn = v.earn;
  }
  return { rec: out, fix };
}

module.exports = { saleIncentive, schemeIncentive, withServerIncentive, goldLevel, pctNum };
