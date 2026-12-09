// node functions/scorecard_sales_test.mjs
import { createRequire } from 'module';
const require = createRequire(import.meta.url);
const assert = require('assert');
const { _test } = require('./scorecard_sales.js');
const { records, monthFields, dayFields, touched, localParts } = _test;

const conv = (at) => [{ at: '2026-12-01T09:00:00.000', text: 'Lead added' }, { at, text: 'Converted to order' }];
const leads = [
  { id: 'L1', ownerId: '6', ownerName: 'Gokul', value: 50000, history: conv('2026-12-09T10:00:00.000') },
  { id: 'L2', ownerId: 'MN-TL1002', ownerName: 'Praveen', value: 30000, history: conv('2026-12-08T10:00:00.000') },
  { id: 'L3', ownerId: '65', value: 999, history: [...conv('2026-12-08T11:00:00.000'), { at: 'x', text: 'Order #7 deleted' }] },
  { id: 'L4', ownerId: '65', value: 5, history: conv('2026-11-30T23:00:00.000') },
];
const sales = [
  { handledById: '6', handledByName: 'Gokul', saleValue: 52000, billDate: '2026-12-09T00:00:00.000', leadId: 'L1' },
  { handledById: '65', handledByName: 'Kaaviya', saleValue: 8000.5, billDate: '2026-12-09T00:00:00.000' },
];
const schemes = [
  { handledById: '6', scheme: 'One Time Deposit', grams: 80.23, date: '2026-12-09T00:00:00.000' },
  { handledById: '67', scheme: 'Monthly Scheme (New)', amount: 10000, date: '2026-12-07T00:00:00.000' },
];
const recs = records(sales, schemes, leads);
const slotOf = { 6: 'gokul', 65: 'kaaviya', 67: 'nisha', 73: 'asha' };
const m = monthFields(recs, 2026, 12, slotOf);
assert.strictEqual(m.totalSalesActual, 52000 + 8000.5 + 30000, 'L1 counted once (its sale), L3 deleted, L4 is November');
assert.strictEqual(m.salesOrdersActual, 3);
assert.strictEqual(m.gokulSales, 52000);
assert.strictEqual(m.kaaviyaSales, 8000.5);
assert.strictEqual(m.nishaSales, 0);
assert.strictEqual(m.schemeConversionsActual, 80.23);
assert.strictEqual(m.monthlySchemeActual, 10000);
assert.strictEqual(m.gokulGold, 80.23);
assert.strictEqual(m.nishaSchemes, 10000);
assert.deepStrictEqual(monthFields(recs, 2020, 1, slotOf), {}, 'a month with nothing is left alone');
// From December 2026 an empty month is recorded as zero (stale numbers go).
const empty = monthFields(recs, 2027, 3, slotOf);
assert.strictEqual(empty.totalSalesActual, 0);
assert.strictEqual(empty.salesOrdersActual, 0);
assert.strictEqual(empty.monthlySchemeActual, 0);
assert.strictEqual(empty.gokulGold, 0);

const d = dayFields(recs, '2026-12-09');
assert.strictEqual(d.count, 2);
assert.strictEqual(d.value, 60000.5);
assert.strictEqual(d.depositGrams, 80.23);
assert.strictEqual(d.people[0].name, 'Gokul');
assert.strictEqual(dayFields(recs, '2026-12-08').value, 30000);

// Server times with a zone are read in India time.
assert.deepStrictEqual(localParts('2026-11-30T20:00:00.000Z'), { y: 2026, m: 12, d: 1 });
assert.deepStrictEqual(localParts('2026-12-09T00:00:00.000'), { y: 2026, m: 12, d: 9 });

// A sale moved from one day to another touches both.
const t = touched({ billDate: '2026-11-30T00:00:00.000' }, { billDate: '2026-12-02T00:00:00.000' }, 'sale');
assert.deepStrictEqual(t.months, [{ y: 2026, m: 11 }, { y: 2026, m: 12 }]);
assert.deepStrictEqual(t.days, ['2026-11-30', '2026-12-02']);
assert.deepStrictEqual(touched(null, leads[1], 'lead').days, ['2026-12-08']);
console.log('scorecard_sales ok');
