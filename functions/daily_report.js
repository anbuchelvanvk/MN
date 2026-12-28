// MN Family — automatic "Daily Report / To-Do Updates" group.
//
// Every day at 9:00 PM India time this posts one message per staff member
// into the DAILY_REPORTS group chat, with no one doing anything:
//   * absent today  ->  "[Name] - Absent on [Date]."
//   * otherwise     ->  their to-do list for the day: what they completed,
//                       what they did not complete, and what carries
//                       forward to tomorrow.
// Each phone keeps daily_reports/{date}/people/{empId} up to date with its
// owner's to-dos; attendance comes from HR's sheet via daily_reports/{date}.
// Anyone who did not open the app today still gets a line, built from the
// to-dos stored on the server.

const { onSchedule } = require('firebase-functions/v2/scheduler');
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { getFirestore } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');

const db = getFirestore();
const GROUP = 'DAILY_REPORTS';
const GROUP_NAME = 'Daily Report / To-Do Updates';
const BOT_ID = 'MN_DAILY_REPORT';
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/** Today's date in India as { key: 'YYYY-MM-DD', label: '30 Nov 2026' }. */
function indiaToday(now = new Date()) {
  const ist = new Date(now.getTime() + 5.5 * 3600 * 1000);
  const y = ist.getUTCFullYear();
  const m = ist.getUTCMonth();
  const d = ist.getUTCDate();
  const key = `${y}-${String(m + 1).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
  return { key, label: `${d} ${MONTHS[m]} ${y}`, y, m, d };
}

function dayLabel(key) {
  const [y, m, d] = String(key).split('-').map(Number);
  return y && m && d ? `${d} ${MONTHS[m - 1]}` : key;
}

/** Everyone on the staff list (CEO excluded), from every *_employees collection. */
async function staffList() {
  const cols = (await db.listCollections()).filter((c) => c.id.endsWith('_employees'));
  const people = new Map();
  for (const c of cols) {
    const snap = await c.get();
    for (const doc of snap.docs) {
      const e = doc.data() || {};
      const id = String(e.id || doc.id).trim();
      const roleType = String(e.roleType || '').toLowerCase();
      if (!id || roleType === 'ceo' || id.toUpperCase() === 'MN-CEO01') continue;
      if (['relieved', 'inactive', 'deleted'].includes(String(e.status || '').toLowerCase())) continue;
      if (!people.has(id)) {
        people.set(id, {
          id,
          name: String(e.name || id).trim(),
          // The GTM Engineer's record may still have the old title.
          role: String(e.role || '').trim().replace(/^(online )?analytical consultant( \(AC\))?$/i, 'GTM Engineer'),
          dept: String(e.dept || '').trim(),
          roleType,
        });
      }
    }
  }
  return [...people.values()].sort((a, b) => a.name.localeCompare(b.name));
}

// Not in the group until the CEO or HR adds them in the app (the app has the
// same list); the first choice made there replaces it.
const DEFAULT_REMOVED = ['EXT-CC', 'EXT-DVP', 'EXT-OSS'];

/** Staff ids (lower case) the CEO or HR took out of the Daily Reports group. */
async function removedPeople() {
  const snap = await db.collection('app_settings').doc('daily_report_people').get();
  const saved = snap.exists ? snap.get('removed') : null;
  return new Set((Array.isArray(saved) ? saved : DEFAULT_REMOVED).map((x) => String(x).trim().toLowerCase()));
}

/** Server-side to-dos (assigned and personal) for one person, for people who did not open the app. */
function serverTasksFor(empId, allTodos, today) {
  const out = [];
  for (const t of allTodos) {
    if (String(t.empId || '') !== empId) continue;
    const daily = t.isDefaultSop === true;
    const status = String(t.status || 'pending');
    let planned = t.forDate ? String(t.forDate).slice(0, 10) : null;
    if (!planned && String(t.id || '').startsWith('TODO-')) {
      const ms = Number(String(t.id).slice(5).split('-')[0]);
      if (ms > 1600000000000) planned = indiaToday(new Date(ms)).key;
    }
    const misses = Array.isArray(t.misses) ? t.misses : [];
    const missedToday = misses.filter((m) => m && m.on === today).pop();
    if (missedToday && status !== 'completed') {
      out.push({
        title: t.title, due: t.due, status: 'notdone', daily,
        reason: missedToday.reason || '', movedTo: missedToday.to || '',
      });
      continue;
    }
    if (status === 'completed') {
      const doneDay = t.lastCompletedDate || planned;
      if (doneDay !== today) {
        // A daily to-do finished on an earlier day is due again today.
        if (daily) out.push({ title: t.title, due: t.due, status: 'pending', daily });
        continue;
      }
      out.push({ title: t.title, due: t.due, status: 'done', daily });
    } else {
      if (planned && planned > today) continue;
      out.push({
        title: t.title,
        due: t.due,
        status: status === 'postponed' ? 'later' : 'pending',
        daily,
        carriedFrom: planned && planned < today && !daily ? planned : undefined,
      });
    }
  }
  return out;
}

function line(t) {
  const due = t.due ? ` (${t.due})` : '';
  const by = t.assignedBy ? ` · by ${t.assignedBy}` : '';
  return `${t.title}${due}${by}`;
}

/** The report text for one person. */
function buildReport(p, tasks, { label }, fromApp) {
  const header = `📋 ${p.name}${p.role ? ` · ${p.role}` : ''}\n${label}`;
  if (!tasks.length) {
    return `${header}\n\nNo to-dos on the list today.${fromApp ? '' : '\n(The app was not opened today.)'}`;
  }
  const done = tasks.filter((t) => t.status === 'done');
  const notDone = tasks.filter((t) => t.status !== 'done');
  const carry = notDone.filter((t) => !t.daily);
  const total = tasks.length;
  const parts = [header, '', `Overall: ${done.length} of ${total} done`];

  parts.push('', `🗒️ To-do list for today (${total})`);
  tasks.forEach((t, i) => {
    const mark = t.status === 'done' ? '✅' : (t.status === 'notdone' ? '❌' : (t.status === 'later' ? '🕒' : '⬜'));
    const moved = t.carriedFrom ? ` ↪ from ${dayLabel(t.carriedFrom)}` : '';
    parts.push(`${i + 1}. ${mark} ${line(t)}${moved}`);
  });

  parts.push('', `✅ Completed (${done.length})`);
  if (done.length) done.forEach((t, i) => parts.push(`${i + 1}. ${line(t)}`));
  else parts.push('None');

  parts.push('', `❌ Not completed (${notDone.length})`);
  if (notDone.length) {
    notDone.forEach((t, i) => {
      const why = t.reason ? ` · reason: ${t.reason}` : '';
      const moved = t.movedTo && !t.daily ? ` · moved to ${dayLabel(t.movedTo)}` : (t.status === 'later' ? ' · moved to later' : '');
      parts.push(`${i + 1}. ${line(t)}${why}${moved}`);
    });
  } else {
    parts.push('None 🎉');
  }

  parts.push('', `↪️ Carried forward to tomorrow (${carry.length})`);
  if (carry.length) {
    carry.forEach((t, i) => {
      const since = t.carriedFrom ? ` · pending since ${dayLabel(t.carriedFrom)}` : '';
      const to = t.movedTo ? ` · to ${dayLabel(t.movedTo)}` : '';
      parts.push(`${i + 1}. ${line(t)}${since}${to}`);
    });
  } else {
    parts.push('None');
  }
  if (!fromApp) parts.push('', '(The app was not opened today; daily routine ticks are not included.)');
  return parts.join('\n');
}

async function postDailyReports(now = new Date()) {
  const today = indiaToday(now);
  const dayRef = db.collection('daily_reports').doc(today.key);
  const [daySnap, peopleSnap, todosSnap, everyone, removed] = await Promise.all([
    dayRef.get(),
    dayRef.collection('people').get(),
    db.collection('personal_todos').get(),
    staffList(),
    removedPeople(),
  ]);
  const staff = everyone.filter((p) => !removed.has(p.id.toLowerCase()));
  const attendance = (daySnap.exists && daySnap.get('attendance')) || {};
  const snapshots = new Map(peopleSnap.docs.map((d) => [d.id, d.data()]));
  const todos = todosSnap.docs.map((d) => ({ id: d.id, ...d.data() }));

  let present = 0;
  let absent = 0;
  const batch = db.batch();
  let order = 0;
  const base = Date.now();
  for (const p of staff) {
    const snap = snapshots.get(p.id);
    const status = String(attendance[p.id] || (snap && snap.attendance) || '');
    let text;
    if (status === 'absent') {
      absent++;
      text = `${p.name} - Absent on ${today.label}.`;
    } else if (status === 'weekOff') {
      text = `${p.name} - Week off on ${today.label}.`;
    } else {
      present++;
      const fromApp = !!(snap && Array.isArray(snap.tasks));
      const tasks = fromApp ? snap.tasks : serverTasksFor(p.id, todos, today.key);
      text = buildReport({ ...p, role: (snap && snap.role) || p.role }, tasks, today, fromApp);
    }
    const id = `DR-${today.key}-${p.id}`.replace(/[^A-Za-z0-9_-]/g, '_');
    batch.set(db.collection('mn_team_chats').doc(id), {
      id,
      senderId: BOT_ID,
      senderName: 'Daily Report',
      senderRole: 'Automatic 9 PM report',
      receiverId: GROUP,
      text,
      // Keep the people in alphabetical order inside the group.
      timestamp: new Date(base + order++).toISOString(),
      isRead: false,
      readBy: [],
      likedBy: [],
      reactions: [],
      isPinned: false,
      reportDate: today.key,
      reportFor: p.id,
    });
  }
  await batch.commit();
  await dayRef.set({ postedAt: new Date().toISOString(), posted: staff.length }, { merge: true });
  await notifyGroup(today, staff.length, present, absent, removed);
  return { date: today.key, posted: staff.length, present, absent };
}

/** Everyone's role (empId -> roleType), the CEO included. */
async function rolesById() {
  const roles = new Map([['MN-CEO01', 'ceo']]);
  const cols = (await db.listCollections()).filter((c) => c.id.endsWith('_employees'));
  for (const c of cols) {
    for (const doc of (await c.get()).docs) {
      const e = doc.data() || {};
      const id = String(e.id || doc.id).trim();
      if (id && !roles.has(id)) roles.set(id, String(e.roleType || '').toLowerCase());
    }
  }
  return roles;
}

/** The 9 PM alert's words for someone with [role]: the CEO and HR get the
 * whole company's numbers; everyone else only sees their team's reports. */
function alertBody(role, today, count, present, absent) {
  if (role === 'ceo' || role === 'hr') return `${today.label}: ${count} reports are in · ${present} working, ${absent} absent`;
  return `${today.label}: your team's to-do reports are in.`;
}

/** One push for the whole batch (not one per person), skipping people who muted the group. */
async function notifyGroup(today, count, present, absent, removed) {
  if (!count) return;
  const roles = await rolesById();
  const byBody = new Map();
  for (const d of (await db.collection('push_tokens').get()).docs) {
    const muted = d.get('muted') || [];
    if (muted.includes(GROUP)) continue;
    // The CEO always gets them; people taken out of the group do not.
    if (removed.has(d.id.toLowerCase()) && roles.get(d.id) !== 'ceo') continue;
    const body = alertBody(roles.get(d.id) || '', today, count, present, absent);
    if (!byBody.has(body)) byBody.set(body, []);
    for (const t of d.get('tokens') || []) if (t) byBody.get(body).push(t);
  }
  for (const [body, tokens] of byBody) await sendAlert(tokens, body);
}

async function sendAlert(tokens, body) {
  if (!tokens.length) return;
  const title = `📋 ${GROUP_NAME}`;
  for (let i = 0; i < tokens.length; i += 500) {
    await getMessaging().sendEachForMulticast({
      tokens: tokens.slice(i, i + 500),
      notification: { title, body },
      data: {
        type: 'chat',
        source: 'server',
        title,
        body,
        payload: `chat:${GROUP}|${GROUP_NAME}|Automatic 9 PM reports|true`,
      },
      android: {
        priority: 'high',
        collapseKey: 'daily_report',
        notification: { channelId: 'mn_family_channel_chat', sound: 'default', tag: 'daily_report' },
      },
      apns: { headers: { 'apns-priority': '10' }, payload: { aps: { sound: 'default' } } },
    });
  }
}

exports.dailyReport9pm = onSchedule(
  { schedule: '0 21 * * *', timeZone: 'Asia/Kolkata', region: 'asia-south1', timeoutSeconds: 300 },
  async () => {
    const res = await postDailyReports();
    console.log('Daily reports posted', res);
  },
);

/** CEO only: post today's reports now (for checking; re-posting replaces them). */
exports.postDailyReportsNow = onCall({ region: 'asia-south1' }, async (req) => {
  const email = String((req.auth && req.auth.token && req.auth.token.email) || '').toLowerCase();
  // The CEO is whoever users/{email} says is the CEO (not a hard-wired address).
  const me = email ? await getFirestore().collection('users').doc(email).get() : null;
  if (!me || !me.exists || String(me.get('roleType') || '').toLowerCase() !== 'ceo') {
    throw new HttpsError('permission-denied', 'Only the CEO can do this.');
  }
  return postDailyReports();
});

exports._test = { buildReport, serverTasksFor, indiaToday, alertBody, postDailyReports };
