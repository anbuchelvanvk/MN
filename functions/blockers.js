// Blocker tickets: when one is still open after its due date and time, the
// blocking department's people and team lead (stored on the ticket), the CEO
// and the person who raised it get one notice (pushOnNotice sends the push)
// saying the department must answer why. Runs every 5 minutes so the notice
// goes out even if nobody has the app open. The app does the same check; the
// fixed notice id means only one push is ever sent.
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { getFirestore } = require('firebase-admin/firestore');

const db = getFirestore();

/** The overdue notices for [blockers] at [now] (also used by tests). */
function overdueNotices(blockers, ceoIds, now = Date.now()) {
  const out = [];
  for (const b of blockers) {
    const due = Number(b.dueAtMs);
    if (b.status === 'resolved' || b.lateNotified === true) continue;
    if (!Number.isFinite(due) || due > now) continue;
    const targets = [...new Set([
      ...(Array.isArray(b.notifyEmpIds) ? b.notifyEmpIds : []),
      ...ceoIds,
      b.raisedByEmpId,
    ].map((x) => String(x || '').trim()).filter(Boolean))];
    if (!targets.length) continue;
    out.push({
      blockerId: b.id,
      notice: {
        id: `NOTIF-BLKLATE-${b.id}`,
        title: `⏰ Blocker overdue: ${b.blockingDept || 'department'}`,
        content: `Due ${b.slaDue || ''} and still not solved: ${String(b.issue || '').slice(0, 160)}\n` +
          `${b.blockingDept || 'The department'} must answer why it is late.`,
        type: 'broadcastNotice',
        timestamp: new Date(now).toISOString(),
        senderName: 'Blocker tickets',
        senderRole: 'System',
        senderEmpId: 'BLOCKERS',
        isRead: false,
        readByStaffIds: [],
        likedStaffIds: [],
        dismissedByStaffIds: [],
        targetEmpIds: targets,
        comments: [],
      },
    });
  }
  return out;
}

async function ceoIdsFromUsers() {
  const snap = await db.collection('users').where('roleType', '==', 'ceo').get();
  return [...new Set(['MN-CEO01', ...snap.docs.map((d) => String(d.get('empId') || ''))])].filter(Boolean);
}

async function runBlockerChecks(now = Date.now()) {
  const snap = await db.collection('blockers').where('dueAtMs', '<=', now).get();
  const list = snap.docs.map((d) => ({ id: d.id, ...d.data() }));
  if (!list.some((b) => b.status !== 'resolved' && b.lateNotified !== true)) return { overdue: 0 };
  const notices = overdueNotices(list, await ceoIdsFromUsers(), now);
  for (const n of notices) {
    try {
      await db.collection('company_notifications').doc(n.notice.id).create(n.notice);
    } catch (_) { /* the app already sent it */ }
    await db.collection('blockers').doc(n.blockerId).set({ isLate: true, lateNotified: true }, { merge: true });
  }
  return { overdue: notices.length };
}

exports.overdueNotices = overdueNotices;
exports.blockerOverdue = onSchedule(
  { schedule: 'every 5 minutes', timeZone: 'Asia/Kolkata', region: 'asia-south1', timeoutSeconds: 60 },
  async () => {
    const res = await runBlockerChecks();
    if (res.overdue) console.log('Blocker overdue notices:', res.overdue);
  },
);
