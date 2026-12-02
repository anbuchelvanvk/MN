// Konar nudges (Dec 2026 roadmap): the app reminds people by itself.
//
// Twice a day (10:00 and 17:00 IST) this looks at the online team's records
// and writes notices to `company_notifications`; pushOnNotice (push.js) then
// sends each one as a phone notification to its target people.
//
//  - Workflow steps past their due time: the people still pending, and the OTM.
//  - Shoot-day reminders (Konar p18): a "Content Production" step due tomorrow
//    -> "explain the script today"; due today -> "explain again and rehearse".
//  - Lead follow-ups that are due: the lead owner.
//  - Design requests close to (or past) 24 hours: the designer(s).
//  - Monday: the AC weekly report for last week, if missing.
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { getFirestore } = require('firebase-admin/firestore');

const db = getFirestore();

function ist(now = new Date()) {
  return new Date(now.getTime() + 5.5 * 3600 * 1000);
}
function dayKeyIST(d) {
  const x = ist(d);
  return `${x.getUTCFullYear()}-${String(x.getUTCMonth() + 1).padStart(2, '0')}-${String(x.getUTCDate()).padStart(2, '0')}`;
}

function notice(id, title, content, targets) {
  const t = [...new Set(targets.filter(Boolean))];
  if (!t.length) return null;
  return {
    id,
    title,
    content,
    type: 'broadcastNotice',
    timestamp: new Date().toISOString(),
    senderName: 'Konar reminders',
    senderRole: 'System',
    senderEmpId: 'KONAR',
    isRead: false,
    readByStaffIds: [],
    likedStaffIds: [],
    dismissedByStaffIds: [],
    targetEmpIds: t,
    comments: [],
  };
}

function activeIndex(steps) {
  for (let i = 0; i < steps.length; i++) {
    const s = steps[i];
    const assignees = s.assignees || [];
    const doneBy = s.doneBy || {};
    const everyone = assignees.length > 0 && assignees.every((a) => doneBy[a]);
    const needsPhoto = s.needsPhoto !== undefined ? !!s.needsPhoto : (s.type || 'work') === 'work';
    const photos = s.photos || {};
    const photoOk = !needsPhoto || assignees.some((a) => photos[a] === true);
    const checkers = s.checkers || [];
    const checked = s.checkedBy || {};
    const checksOk = checkers.every((c) => checked[c]);
    if (!(everyone && photoOk && checksOk)) return i;
  }
  return -1;
}

function stepsOf(w) {
  const raw = w.steps || {};
  const n = Number(w.stepCount || Object.keys(raw).length);
  const out = [];
  for (let i = 0; i < n; i++) if (raw[i] || raw[String(i)]) out.push(raw[i] || raw[String(i)]);
  return out;
}

/** Builds the notices for [now] from plain data (also used by tests). */
function buildNudges({ workflows, leads, designs, acReports, otmIds, acIds, designerIds }, now = new Date()) {
  const out = [];
  const today = dayKeyIST(now);
  const tomorrow = dayKeyIST(new Date(now.getTime() + 24 * 3600 * 1000));
  const slot = ist(now).getUTCHours() < 13 ? 'am' : 'pm';

  for (const w of workflows) {
    if (w.cancelled) continue;
    const steps = stepsOf(w);
    const a = activeIndex(steps);
    if (a === -1) continue;
    const s = steps[a];
    const pending = (s.assignees || []).filter((p) => !(s.doneBy || {})[p]);
    const due = s.dueAt ? new Date(s.dueAt) : null;
    if (due && due < now) {
      const n = notice(`NUDGE-LATE-${w.id}-${a}-${today}-${slot}`, `⏰ Late: ${w.title}`,
        `Step ${a + 1}: ${s.title} was due ${dayKeyIST(due)}. Please finish your part.`, [...pending, ...otmIds]);
      if (n) out.push(n);
    }
    if (s.title === 'Content Production' && due && slot === 'am') {
      const dueDay = dayKeyIST(due);
      if (dueDay === tomorrow) {
        const n = notice(`NUDGE-SHOOT-${w.id}-${today}`, `🎬 Shoot tomorrow: ${w.title}`,
          'Explain the script to the character today (Konar p18).', s.assignees || []);
        if (n) out.push(n);
      } else if (dueDay === today) {
        const n = notice(`NUDGE-SHOOT-${w.id}-${today}`, `🎬 Shoot today: ${w.title}`,
          'Explain the script again and rehearse before the shoot.', s.assignees || []);
        if (n) out.push(n);
      }
    }
  }

  for (const l of leads) {
    if (!l.nextFollowUp || l.orderId || ['Happy Customer', 'Not Interested'].includes(l.label)) continue;
    if (new Date(l.nextFollowUp) <= now) {
      const n = notice(`NUDGE-LEAD-${l.id}-${today}-${slot}`, `📞 Follow up: ${l.customerName}`,
        `${l.brand || ''} · ${l.source || ''} · ${l.label || ''}`, [l.ownerId]);
      if (n) out.push(n);
    }
  }

  for (const d of designs) {
    if (d.status === 'delivered') continue;
    const received = new Date(d.receivedAt);
    const hours = (now - received) / 3600000;
    if (hours >= 18) {
      const n = notice(`NUDGE-DESIGN-${d.id}-${today}-${slot}`,
        hours >= 24 ? '🎨 Design is late (24 h)' : '🎨 Design due soon (24 h)',
        `${d.requesterName || ''}: ${String(d.requirement || '').slice(0, 80)}`,
        d.designerId ? [d.designerId] : designerIds);
      if (n) out.push(n);
    }
  }

  // Monday morning: last week's AC report.
  const istNow = ist(now);
  if (istNow.getUTCDay() === 1 && slot === 'am') {
    const lastMonday = dayKeyIST(new Date(now.getTime() - 7 * 24 * 3600 * 1000));
    if (!acReports.some((r) => r.id === lastMonday)) {
      const n = notice(`NUDGE-AC-${lastMonday}`, '📊 AC weekly report due',
        `Please submit the report for the week of ${lastMonday}.`, acIds);
      if (n) out.push(n);
    }
  }
  return out;
}

async function rolesFromUsers() {
  const snap = await db.collection('users').get();
  const by = (code) => snap.docs.filter((d) => String(d.get('roleCode') || '').toUpperCase() === code).map((d) => String(d.get('empId') || '')).filter(Boolean);
  const otm = [...new Set([...by('OTM'), ...snap.docs.filter((d) => d.id === 'praveenkumarotm@mnj.com').map((d) => String(d.get('empId') || ''))])].filter(Boolean);
  const external = snap.docs.filter((d) => String(d.get('roleType') || '') === 'external_support').map((d) => String(d.get('empId') || '')).filter(Boolean);
  return { otmIds: otm, acIds: by('AC'), designerIds: [...new Set([...otm, ...external])] };
}

async function runNudges(now = new Date()) {
  const [wf, leads, designs, ac, roles] = await Promise.all([
    db.collection('workflows').get(),
    db.collection('leads').get(),
    db.collection('design_requests').get(),
    db.collection('ac_reports').get(),
    rolesFromUsers(),
  ]);
  const notices = buildNudges({
    workflows: wf.docs.map((d) => ({ id: d.id, ...d.data() })),
    leads: leads.docs.map((d) => ({ id: d.id, ...d.data() })),
    designs: designs.docs.map((d) => ({ id: d.id, ...d.data() })),
    acReports: ac.docs.map((d) => ({ id: d.id })),
    ...roles,
  }, now);
  // Fixed ids: running twice never sends the same reminder twice.
  let sent = 0;
  for (const n of notices) {
    const ref = db.collection('company_notifications').doc(n.id);
    try {
      await ref.create(n);
      sent++;
    } catch (_) { /* already sent */ }
  }
  return { built: notices.length, sent };
}

exports.konarNudges = onSchedule(
  { schedule: '0 10,17 * * *', timeZone: 'Asia/Kolkata', region: 'asia-south1', timeoutSeconds: 300 },
  async () => {
    const res = await runNudges();
    console.log('Konar nudges', res);
  },
);

exports._test = { buildNudges, activeIndex, dayKeyIST };
