// Decides who is notified, and about what. Kept free of network calls so it
// can be tested on its own. Returns null when nobody should be notified, which
// is also how an event the sender did not cause is refused.
//
// The wording is the same as NotificationText in lib/services/app_activity.dart.

const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/** "17 Dec at 4:05 PM", [offset] minutes east of UTC. */
export function sessionTime(startsAt, offset) {
  const local = new Date(new Date(startsAt).getTime() + offset * 60_000);
  const hour = local.getUTCHours();
  const minute = String(local.getUTCMinutes()).padStart(2, '0');
  return `${local.getUTCDate()} ${months[local.getUTCMonth()]} at ` +
    `${hour % 12 || 12}:${minute} ${hour < 12 ? 'AM' : 'PM'}`;
}

const other = (uids, uid) => uids?.find((item) => item !== uid);

// Each rule gets the document, who reports it, and the reporter's name.
const rules = {
  request(request, uid, name) {
    if (request.senderUid !== uid || request.status !== 'pending') return null;
    return { to: request.receiverUid, body: `${name} wants to swap skills with you` };
  },

  request_answered(request, uid, name, { id }) {
    if (request.receiverUid !== uid) return null;
    if (request.status === 'accepted') {
      return {
        to: request.senderUid,
        body: `${name} accepted your request. Say hello!`,
        data: { requestId: id, accepted: 'true' },
      };
    }
    if (request.status !== 'rejected') return null;
    return { to: request.senderUid, body: `${name} can't swap right now` };
  },

  message(conversation, uid, name, { id }) {
    const last = conversation.lastMessage;
    if (last?.senderUid !== uid) return null;
    return {
      to: other(conversation.participantUids, uid),
      title: name,
      body: last.text,
      data: { requestId: id },
      // Several unread messages from one chat show as one notification.
      tag: `chat-${id}`,
    };
  },

  session(session, uid, name, { offset }) {
    const to = other(session.participantUids, uid);
    if (!session.participantUids?.includes(uid)) return null;
    const what = `Session with ${name} on ${sessionTime(session.startsAt, offset)}`;
    const result = {
      pending: 'Tap to accept or decline.',
      accepted: 'Confirmed.',
      declined: 'Declined.',
      cancelled: 'Cancelled.',
    }[session.status];
    if (!result || (session.status === 'pending' && session.proposedByUid !== uid)) return null;
    return { to, title: what, body: result };
  },

  call(call, uid, name, { id, image }) {
    if (call.callerUid !== uid || call.status !== 'ringing') return null;
    return {
      to: call.calleeUid,
      title: `Incoming ${call.video ? 'video' : 'voice'} call`,
      body: `${name} is calling. Tap to answer.`,
      data: {
        callId: id,
        requestId: call.requestId,
        name,
        image: image ?? '',
        video: String(call.video),
      },
      tag: 'call',
      channel: 'calls',
      ttlSeconds: 30,
      // Android rings by itself, also on a locked screen.
      rings: true,
    };
  },

  missed_call(call, uid, name, { id }) {
    if (call.callerUid !== uid || call.status !== 'missed') return null;
    return {
      to: call.calleeUid,
      body: `Missed call from ${name}`,
      data: { callId: id, requestId: call.requestId },
      tag: 'call',
    };
  },
};

const collections = {
  request: 'swapRequests',
  request_answered: 'swapRequests',
  message: 'conversations',
  session: 'scheduledSessions',
  call: 'calls',
  missed_call: 'calls',
};

/** The document an event is about, or null for an unknown event. */
export function documentPath({ type, id }) {
  const collection = Object.hasOwn(collections, type) ? collections[type] : null;
  return collection && /^[\w-]{1,200}$/.test(id ?? '') ? `${collection}/${id}` : null;
}

// Old events are refused, so nobody can send the same one again later.
const maxAgeMs = 2 * 60_000;

export function noticeFor(event, document, uid, sender, now = Date.now()) {
  if (!document || !(now - new Date(document.updatedAt).getTime() < maxAgeMs)) return null;
  const offset = Number.isInteger(event.offset) && Math.abs(event.offset) <= 840 ? event.offset : 0;
  const notice = rules[event.type](document, uid, sender.name, {
    id: event.id,
    offset,
    image: sender.image,
  });
  if (!notice?.to || notice.to === uid) return null;
  return {
    title: 'SkillSwap',
    ...notice,
    data: { type: event.type, ...notice.data },
  };
}

export function toFcmMessage(notice, { token, platform }, appUrl, now = Date.now()) {
  const ttl = notice.ttlSeconds ?? 24 * 60 * 60;
  const android = { priority: 'HIGH', ttl: `${ttl}s` };
  // Data only: the app shows the full-screen call itself.
  if (notice.rings && platform === 'android') return { token, data: notice.data, android };
  return {
    token,
    notification: { title: notice.title, body: notice.body },
    data: notice.data,
    android: {
      ...android,
      notification: {
        channel_id: notice.channel ?? 'updates',
        // Hidden on a locked screen when the phone is set to hide such details.
        visibility: 'PRIVATE',
        ...(notice.tag ? { tag: notice.tag } : {}),
      },
    },
    apns: {
      headers: { 'apns-expiration': String(Math.floor(now / 1000) + ttl) },
      payload: { aps: { sound: 'default', ...(notice.tag ? { 'thread-id': notice.tag } : {}) } },
    },
    webpush: {
      headers: { TTL: String(ttl) },
      ...(notice.tag ? { notification: { tag: notice.tag } } : {}),
      ...(appUrl ? { fcm_options: { link: appUrl } } : {}),
    },
  };
}

/** Plain values from the Firestore REST format. */
export function fromFirestore(fields = {}) {
  const read = (value) => {
    if ('mapValue' in value) return fromFirestore(value.mapValue.fields);
    if ('arrayValue' in value) return (value.arrayValue.values ?? []).map(read);
    if ('integerValue' in value) return Number(value.integerValue);
    if ('nullValue' in value) return null;
    return Object.values(value)[0];
  };
  return Object.fromEntries(Object.entries(fields).map(([key, value]) => [key, read(value)]));
}
