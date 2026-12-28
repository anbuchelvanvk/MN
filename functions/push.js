// MN Family — real push notifications (they arrive even when the app is closed).
//
// Each phone saves its Firebase Cloud Messaging token in push_tokens/{empId}
// after sign-in. When a notice (company_notifications) or a chat message
// (mn_team_chats) is created, these functions send it to the right people's
// phones, the same way WhatsApp does:
//   * a notice goes to its targetEmpIds / targetEmpId, or to everyone if it
//     has no target;
//   * a direct message goes to the receiver, a group message to everyone
//     (in one of the CEO's groups: to its members);
//   * the sender never gets their own push.
// Dead tokens (app uninstalled, signed out) are removed automatically.

const { onDocumentCreated, onDocumentWritten } = require('firebase-functions/v2/firestore');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');

const db = getFirestore();
const TOKENS = 'push_tokens';
const NOTICE_CHANNEL = 'mn_family_channel_high';
const CHAT_CHANNEL = 'mn_family_channel_chat';

const clip = (s, n) => {
  const t = String(s || '').replace(/\s+/g, ' ').trim();
  return t.length > n ? `${t.slice(0, n - 1)}…` : t;
};

/**
 * token -> empId for the given people (or everyone when ids is null).
 * [mutedKey] (optional) gives the chat id each person would have muted;
 * people who muted it get no push.
 */
async function tokensFor(ids, excludeId, mutedKey) {
  const out = new Map();
  const exclude = String(excludeId || '').trim();
  let docs = [];
  if (ids === null) {
    docs = (await db.collection(TOKENS).get()).docs;
  } else {
    const unique = [...new Set(ids.map((i) => String(i || '').trim()).filter(Boolean))];
    for (let i = 0; i < unique.length; i += 30) {
      const refs = unique.slice(i, i + 30).map((id) => db.collection(TOKENS).doc(id));
      if (refs.length) docs.push(...(await db.getAll(...refs)).filter((d) => d.exists));
    }
  }
  for (const d of docs) {
    if (d.id === exclude) continue;
    if (mutedKey && (d.get('muted') || []).includes(mutedKey(d.id))) continue;
    for (const t of d.get('tokens') || []) {
      if (typeof t === 'string' && t) out.set(t, d.id);
    }
  }
  // A phone signed in as the sender must not ring for their own message.
  if (exclude) {
    const mine = await db.collection(TOKENS).doc(exclude).get();
    for (const t of (mine.exists && mine.get('tokens')) || []) out.delete(t);
  }
  return out;
}

async function send(tokenMap, { title, body, channel, data, collapseKey }) {
  const tokens = [...tokenMap.keys()];
  if (!tokens.length) return { sent: 0 };
  let sent = 0;
  const dead = [];
  for (let i = 0; i < tokens.length; i += 500) {
    const batch = tokens.slice(i, i + 500);
    const res = await getMessaging().sendEachForMulticast({
      tokens: batch,
      notification: { title, body },
      data: { ...data, title, body, source: 'server' },
      android: {
        priority: 'high',
        collapseKey,
        notification: {
          channelId: channel,
          sound: 'default',
          defaultVibrateTimings: true,
          visibility: 'public',
          notificationPriority: 'PRIORITY_MAX',
          tag: collapseKey,
        },
      },
      apns: {
        headers: { 'apns-priority': '10' },
        payload: { aps: { sound: 'default', badge: 1, 'content-available': 1 } },
      },
    });
    sent += res.successCount;
    res.responses.forEach((r, idx) => {
      const code = r.error && r.error.code;
      if (code === 'messaging/registration-token-not-registered' ||
          code === 'messaging/invalid-registration-token' ||
          code === 'messaging/invalid-argument') {
        dead.push(batch[idx]);
      }
    });
  }
  await Promise.all(dead.map((t) => db.collection(TOKENS).doc(tokenMap.get(t))
    .update({ tokens: FieldValue.arrayRemove(t) }).catch(() => null)));
  return { sent, removed: dead.length };
}

const LEADER_ROLES = new Set(['ceo', 'hr', 'team_lead', 'dept_head']);
const GREETING_TYPES = new Set(['birthday', 'anniversary']);

async function mayRingEveryone(n) {
  if (GREETING_TYPES.has(String(n.type || '').toLowerCase())) return true;
  const empId = String(n.senderEmpId || '').trim();
  if (!empId) return false;
  const snap = await db.collection('users').where('empId', '==', empId).limit(1).get();
  if (snap.empty) return false;
  const u = snap.docs[0].data();
  return LEADER_ROLES.has(String(u.roleType || '').toLowerCase()) || String(u.roleCode || '').toUpperCase() === 'OTM';
}

/** "Staff relieved" / "joined" announcements: never pushed. */
const STAFF_MOVEMENT = /staff relieved|relieved from mn jewel park|has officially relieved|staff joined|has joined mn jewel park|added to the group and is now a part of mn family/i;
function isStaffMovement(text) {
  return STAFF_MOVEMENT.test(String(text || ''));
}

exports.pushOnNotice = onDocumentCreated({ document: 'company_notifications/{id}', region: 'asia-south1' }, async (event) => {
  const n = event.data && event.data.data();
  if (!n) return;
  const title = clip(n.title, 90);
  const body = clip(n.content, 220);
  if (!title || !body) return;
  if (isStaffMovement(`${n.title} ${n.content}`)) {
    console.log('Notice', event.params.id, 'is a joined/relieved announcement: no push');
    return;
  }
  const targets = Array.isArray(n.targetEmpIds) && n.targetEmpIds.length
    ? n.targetEmpIds
    : (n.targetEmpId ? [n.targetEmpId] : null);
  // A notice for everyone rings every phone only when a lead, HR, the CEO
  // or the OTM sent it, or it is a birthday / anniversary greeting (which
  // any phone posts automatically). Anyone else's stays in the app's
  // notice list without a push, so nobody can ring the whole company.
  if (targets === null && !(await mayRingEveryone(n))) {
    console.log('Notice', event.params.id, 'for everyone from', n.senderEmpId || '?', 'saved without a push');
    return;
  }
  const tokens = await tokensFor(targets, n.senderEmpId);
  return send(tokens, {
    title,
    body,
    channel: NOTICE_CHANNEL,
    collapseKey: `notice_${event.params.id}`.slice(0, 60),
    data: { type: 'notice', payload: `company_notif:${event.params.id}` },
  });
});

exports.pushOnChat = onDocumentCreated({ document: 'mn_team_chats/{id}', region: 'asia-south1' }, async (event) => {
  const m = event.data && event.data.data();
  if (!m || !m.senderId || m.senderId === 'MN_FAMILY') return;
  // The 9 PM report group sends one summary push itself (daily_report.js).
  if (m.receiverId === 'DAILY_REPORTS' || m.senderId === 'MN_DAILY_REPORT') return;
  const isGroup = m.receiverId === 'ALL_HANDS';
  const text = clip(m.text, 200) || (m.attachmentType === 'image' ? '📷 Photo' : '📎 Attachment');
  const sender = clip(m.senderName || 'Colleague', 40);
  const title = isGroup ? `💬 ${sender} · MN Family group` : `💬 ${sender}`;
  // A muted chat stays silent: the group id for the group, the sender for a DM.
  const tokens = await tokensFor(isGroup ? null : [m.receiverId], m.senderId,
    () => (isGroup ? 'ALL_HANDS' : m.senderId));
  const peerId = isGroup ? 'ALL_HANDS' : m.senderId;
  return send(tokens, {
    title,
    body: text,
    channel: CHAT_CHANNEL,
    collapseKey: `chat_${peerId}`.slice(0, 60),
    data: {
      type: 'chat',
      payload: `chat:${peerId}|${isGroup ? 'MN All-Hands Workforce' : sender}|${isGroup ? 'All Employees' : (m.senderRole || 'Staff')}|${isGroup}`,
    },
  });
});

/** A message in one of the CEO's groups: only its members' phones ring. */
exports.pushOnGroupChat = onDocumentCreated({ document: 'chat_groups/{groupId}/messages/{id}', region: 'asia-south1' }, async (event) => {
  const m = event.data && event.data.data();
  if (!m || !m.senderId) return;
  const groupId = event.params.groupId;
  const group = await db.collection('chat_groups').doc(groupId).get();
  if (!group.exists) return;
  const name = clip(group.get('name') || 'Group', 40);
  const text = clip(m.text, 200) || (m.attachmentType === 'image' ? '📷 Photo' : '📎 Attachment');
  const tokens = await tokensFor(group.get('members') || [], m.senderId, () => groupId);
  return send(tokens, {
    title: `💬 ${clip(m.senderName || 'Colleague', 40)} · ${name}`,
    body: text,
    channel: CHAT_CHANNEL,
    collapseKey: `chat_${groupId}`.slice(0, 60),
    data: { type: 'chat', payload: `chat:${groupId}|${name}|Group|true` },
  });
});

/** One phone = one person: when a token is saved for someone, drop it from everyone else. */
exports.pushTokenOwner = onDocumentWritten({ document: `${TOKENS}/{empId}`, region: 'asia-south1' }, async (event) => {
  const after = event.data && event.data.after && event.data.after.data();
  const before = event.data && event.data.before && event.data.before.data();
  if (!after) return;
  const old = new Set((before && before.tokens) || []);
  const added = (after.tokens || []).filter((t) => !old.has(t));
  for (const t of added) {
    const others = await db.collection(TOKENS).where('tokens', 'array-contains', t).get();
    await Promise.all(others.docs.filter((d) => d.id !== event.params.empId)
      .map((d) => d.ref.update({ tokens: FieldValue.arrayRemove(t) })));
  }
});
