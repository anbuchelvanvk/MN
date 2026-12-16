// The server's incentive (incentive.js) gives the same answers as the app's
// model for every case in incentive_cases.json.gz, which
// test/v191_server_incentive_parity_test.dart writes from the Dart model.
//   node functions/incentive_test.mjs
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { gunzipSync } from 'node:zlib';
import assert from 'node:assert/strict';

const require = createRequire(import.meta.url);
const { saleIncentive, schemeIncentive, withServerIncentive } = require('./incentive.js');
const cases = JSON.parse(gunzipSync(readFileSync(new URL('./incentive_cases.json.gz', import.meta.url))).toString('utf8'));

let checked = 0;
for (const c of cases.sales) {
  const v = saleIncentive(c.input);
  const at = `sale ${c.input.id} ${JSON.stringify(c.input)}`;
  assert.equal(v.incentivePct, c.incentivePct, `incentive % ${at}`);
  assert.equal(v.earn, c.earn, `earn ${at}`);
  assert.equal(v.incentiveText, c.incentiveText, `incentive text ${at}`);
  assert.equal(v.withoutGst, c.withoutGst, `without GST ${at}`);
  checked++;
}
for (const c of cases.schemes) {
  const v = schemeIncentive(c.input);
  const at = `scheme ${JSON.stringify(c.input)}`;
  assert.equal(v.incentivePct, c.incentivePct, `incentive % ${at}`);
  assert.equal(v.earn, c.earn, `earn ${at}`);
  assert.equal(v.withoutGst, c.withoutGst, `without GST ${at}`);
  checked++;
}

// A sale whose phone claimed a higher incentive: the server puts its own
// figures in the record and in the sheet row.
const cheat = {
  metal: 'Gold', kind: 'regular', saleType: 'One to one', detail: 'Ready Stock',
  actualVa: '18', making: '12', saleValue: 100000,
  incentivePct: 0.5, earn: 485,
  sheetCells: ['B1', '09/12', 'MN Jewel Park', 100000, 'No', 'No', 'Ring', 'Ready Stock', 'Cash', '12%', 'Nil', 'Store', 'Gokul', 'One to one', '0.50%', 100000, 97000, 485],
};
const { rec, fix } = withServerIncentive('sale', cheat);
assert.equal(rec.incentivePct, 0, 'a 6-point VA cut earns nothing');
assert.equal(rec.earn, 0);
assert.equal(rec.sheetCells[14], '0.00%');
assert.equal(rec.sheetCells[17], 0);
assert.deepEqual(Object.keys(fix).sort(), ['earn', 'incentivePct', 'sheetCells']);
const honest = withServerIncentive('sale', { ...cheat, ...rec });
assert.deepEqual(honest.fix, {}, 'correct figures are left alone');

// A scheme whose phone claimed first-time 5% for a returning customer.
const scheme = withServerIncentive('scheme', {
  scheme: 'Monthly Scheme (Old)', amount: 2000, firstTime: false, incentivePct: 5, earn: 97,
  extraCells: [{ header: 'Incentive', value: '5.00%' }, { header: 'Earn Value', value: 97 }],
});
assert.equal(scheme.rec.incentivePct, 2.5);
assert.equal(scheme.rec.earn, 48);
assert.deepEqual(scheme.rec.extraCells, [{ header: 'Incentive', value: '2.50%' }, { header: 'Earn Value', value: 48 }]);

console.log(`incentive ok: ${checked} cases match the app, and phone figures are replaced`);
