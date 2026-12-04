// Leads converted on an old app version became "order" workflows (WF-...)
// instead of Online Orders. This makes the Online Order the app would have
// made (same stages and checklist), points the lead at it, and removes the
// old order workflow when nobody has started it.
//
// Dry run:  node tools/repair_old_lead_orders.mjs "<abs path>/tools/service-account.json"
// Apply:    node tools/repair_old_lead_orders.mjs "<abs path>/tools/service-account.json" --apply
// Needs Flutter's dart on PATH (for tools/order_template.dart).
import { createRequire } from 'node:module';
import { execFileSync } from 'node:child_process';
import { writeFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const require = createRequire(join(here, '..', 'functions', 'package.json'));
const { initializeApp, cert } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');

const keyFile = process.argv[2] || join(here, 'service-account.json');
const apply = process.argv.includes('--apply');
initializeApp({ credential: cert(require(keyFile)) });
const db = getFirestore();

const day = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
const channel = (s) => (s.startsWith('WhatsApp') ? 'WhatsApp' : s === 'Instagram' || s === 'Facebook' ? 'Instagram' : s === 'Call / Walk-in' ? 'Direct Call' : 'Website');
const template = (d) => JSON.parse(execFileSync('dart', ['run', join(here, 'order_template.dart'), day(d)], { cwd: join(here, '..'), shell: true }).toString());

const emps = new Map();
for (const c of (await db.listCollections()).filter((c) => c.id.endsWith('_employees'))) {
  for (const d of (await c.get()).docs) emps.set(d.id, d.data());
}
const byRole = (code) => [...emps.entries()].find(([, e]) => String(e.roleCode || '').toUpperCase() === code);

const writes = [];
const backup = [];
for (const d of (await db.collection('leads').get()).docs) {
  const l = d.data();
  if (!String(l.orderId || '').startsWith('WF-')) continue;
  const wfRef = db.doc(`workflows/${l.orderId}`);
  const wf = (await wfRef.get()).data();
  const conv = [...(l.history || [])].reverse().find((h) => h.text === 'Converted to order');
  const at = new Date(conv?.at || l.updatedAt || Date.now());
  const orderId = `L${String(at.getTime()).slice(5)}`;
  if ((await db.doc(`online_orders/${orderId}`).get()).exists) {
    console.log(`online_orders/${orderId} already exists; skipping ${d.id}`);
    continue;
  }
  const owner = emps.get(l.ownerId);
  const ownerRole = String(owner?.roleCode || '').toUpperCase();
  const [hid, h] = ownerRole === 'OS1' || ownerRole === 'OS2'
    ? [l.ownerId, owner]
    : (byRole(l.brand === 'Vadivam' ? 'OS2' : 'OS1') || [l.brand === 'Vadivam' ? '67' : '65', { name: l.brand === 'Vadivam' ? 'Nisha' : 'Kaaviya' }]);
  const t = template(at);
  const delivery = new Date(at.getTime() + 7 * 86400000);
  const order = {
    orderId,
    customerName: l.customerName,
    salesChannel: channel(String(l.source || '')),
    handledByEmpId: hid,
    handledByName: h.name,
    brand: l.brand,
    expectedDeliveryDate: day(delivery),
    createdAt: day(at),
    jewelleryCategory: 'Pendant',
    jewelleryRequirements: { ...(l.requirement ? { notes: l.requirement } : {}), fromLead: d.id },
    status: 'active',
    reallocatedToEmpId: null,
    reallocatedToName: null,
    reallocatedByEmpId: null,
    stages: t.stages,
    checklist: t.checklist,
  };
  const todo = {
    id: `task_order_${orderId}`,
    empId: hid,
    title: `📦 Process Online Order #${orderId} (${l.brand} - ${l.customerName})`,
    category: 'Online Order Workflow',
    isDefaultSop: false,
    assignedByRole: 'dept_head',
    assignedByName: l.ownerName || 'Online team',
    due: order.expectedDeliveryDate,
    priority: 'High',
    status: 'pending',
    isImmutable: false,
  };
  const lead = {
    ...l,
    orderId,
    history: [...(l.history || []), { at: new Date().toISOString(), by: 'App repair', text: `Online order #${orderId}` }],
  };
  backup.push({ lead: d.id, data: l, workflow: wf ?? null });
  writes.push(['set', `online_orders/${orderId}`, order]);
  writes.push(['set', `personal_todos/${todo.id}`, todo]);
  writes.push(['set', `leads/${d.id}`, lead]);
  const started = wf && Object.values(wf.steps || {}).some((s) => Object.keys(s.doneBy || {}).length || Object.keys(s.checkedBy || {}).length);
  if (wf && !started) writes.push(['delete', `workflows/${l.orderId}`]);
  console.log(`${d.id} (${l.customerName}, ${l.brand}, ₹${l.value}) -> online order #${orderId}, handled by ${h.name}${wf && !started ? '; old order workflow removed' : wf ? '; old workflow kept (has progress)' : ''}`);
}

if (!writes.length) {
  console.log('Nothing to repair.');
  process.exit(0);
}
if (!apply) {
  console.log(`\nDry run: ${writes.length} writes. Run again with --apply.`);
  process.exit(0);
}
mkdirSync(join(here, 'backups'), { recursive: true });
const file = join(here, 'backups', `lead_orders_before_repair_${new Date().toISOString().replace(/[:.]/g, '-')}.json`);
writeFileSync(file, JSON.stringify(backup, null, 2));
console.log(`Backup: ${file}`);
const batch = db.batch();
for (const [op, p, data] of writes) (op === 'set' ? batch.set(db.doc(p), data) : batch.delete(db.doc(p)));
await batch.commit();
console.log(`Done: ${writes.length} writes.`);
process.exit(0);
