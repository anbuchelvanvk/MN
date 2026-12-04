// Reminder pushes: every minute, each reminder whose time has come gets one
// push to its owner (through a company notice, which pushOnNotice sends).
// The phone also rings its own alarm; this push reaches the person even if
// that phone's alarm could not ring (app removed from memory, another phone).
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { getFirestore } = require('firebase-admin/firestore');

const db = getFirestore();
const WINDOW_MS = 6 * 3600 * 1000; // ignore reminders older than 6 hours

/** The notices to send for [reminders] at [now] (also used by tests). */
function duePushes(reminders, now = Date.now()) {
  const out = [];
  for (const r of reminders) {
    const at = Number(r.atMs);
    if (!r.empId || !Number.isFinite(at)) continue;
    if (r.status === 'done') continue;
    if (at > now || at < now - WINDOW_MS) continue;
    if (Number(r.pushedAtMs) === at) continue; // already pushed for this time
    out.push({
      reminderId: r.id,
      atMs: at,
      notice: {
        id: `REMIND-${r.id}-${at}`,
        title: `⏰ Reminder: ${String(r.title || '').slice(0, 80)}`,
        content: String(r.note || '').trim() || 'It is time for your reminder.',
        type: 'broadcastNotice',
        timestamp: new Date(now).toISOString(),
        senderName: 'Reminder',
        senderRole: 'System',
        senderEmpId: 'REMINDER',
        isRead: false,
        readByStaffIds: [],
        likedStaffIds: [],
        dismissedByStaffIds: [],
        targetEmpIds: [String(r.empId)],
        comments: [],
      },
    });
  }
  return out;
}

async function runReminderPushes(now = Date.now()) {
  const snap = await db.collection('reminders')
    .where('atMs', '<=', now)
    .where('atMs', '>=', now - WINDOW_MS)
    .get();
  const pushes = duePushes(snap.docs.map((d) => ({ id: d.id, ...d.data() })), now);
  let sent = 0;
  for (const p of pushes) {
    try {
      await db.collection('company_notifications').doc(p.notice.id).create(p.notice);
      sent++;
    } catch (_) { /* already sent */ }
    await db.collection('reminders').doc(p.reminderId).set({ pushedAtMs: p.atMs }, { merge: true });
  }
  return { due: pushes.length, sent };
}

exports.reminderPush = onSchedule(
  { schedule: 'every 1 minutes', timeZone: 'Asia/Kolkata', region: 'asia-south1', timeoutSeconds: 60 },
  async () => {
    const res = await runReminderPushes();
    if (res.due) console.log('Reminder pushes', res);
  },
);

exports._test = { duePushes };
