// Decides who is notified, and about what. Kept free of Firebase calls so it
// can be tested on its own. Returns null when nobody should be notified.
//
// Message text is never included: notifications can show on a locked screen.

export function requestCreated(request, name) {
  return {
    to: request.receiverUid,
    title: 'New swap request',
    body: `${name} can teach you ${request.offeredSkill} and wants to learn ${request.requestedSkill}.`,
    data: { type: 'request' },
  };
}

export function requestAnswered(before, after, name) {
  if (before.status === after.status) return null;
  if (after.status === 'accepted') {
    return {
      to: after.senderUid,
      title: 'Request accepted',
      body: `${name} accepted your swap request. You can chat now.`,
      data: { type: 'request_answered' },
    };
  }
  if (after.status === 'rejected') {
    return {
      to: after.senderUid,
      title: 'Request declined',
      body: `${name} declined your swap request.`,
      data: { type: 'request_answered' },
    };
  }
  return null;
}

const messageKinds = { image: 'a photo', video: 'a video', voice: 'a voice message', file: 'a document' };

export function messageCreated(message, conversation, requestId, name) {
  const to = conversation.participantUids.find((uid) => uid !== message.senderUid);
  if (!to) return null;
  return {
    to,
    title: name,
    body: `Sent you ${messageKinds[message.attachment?.kind] ?? 'a message'}.`,
    data: { type: 'message', requestId },
    // Several unread messages from one chat show as one notification.
    tag: `chat-${requestId}`,
  };
}

const other = (session, uid) => session.participantUids.find((item) => item !== uid);

export function sessionCreated(session, name) {
  return {
    to: other(session, session.proposedByUid),
    title: 'New session proposal',
    body: `${name} proposed a session time. Open it to accept or decline.`,
    data: { type: 'session' },
  };
}

// Either student can decline or cancel and the document does not record who
// did, so both are told, in wording that is true for both.
export function sessionUpdated(before, after) {
  if (before.status === after.status) return [];
  if (after.status === 'accepted') {
    return [{
      to: after.proposedByUid,
      title: 'Session confirmed',
      body: 'Your session proposal was accepted.',
      data: { type: 'session' },
    }];
  }
  const word = { declined: 'declined', cancelled: 'cancelled' }[after.status];
  if (!word) return [];
  return after.participantUids.map((to) => ({
    to,
    title: `Session ${word}`,
    body: `A session was ${word}. Open Sessions for details.`,
    data: { type: 'session' },
  }));
}

export function callCreated(call, name) {
  return {
    to: call.calleeUid,
    title: call.video ? 'Incoming video call' : 'Incoming voice call',
    body: `${name} is calling. Tap to answer.`,
    data: { type: 'call' },
    tag: 'call',
    channel: 'calls',
    ttlSeconds: 45,
  };
}

export function callUpdated(before, after, name) {
  if (before.status !== 'ringing' || after.status !== 'missed') return null;
  return {
    to: after.calleeUid,
    title: 'Missed call',
    body: `${name} tried to call you.`,
    data: { type: 'missed_call', requestId: after.requestId },
    // Replaces the "incoming call" notification.
    tag: 'call',
  };
}

export function toFcmMessage(notice, tokens, appUrl) {
  const ttl = notice.ttlSeconds ?? 24 * 60 * 60;
  return {
    tokens,
    notification: { title: notice.title, body: notice.body },
    data: notice.data,
    android: {
      priority: 'high',
      ttl: ttl * 1000,
      notification: {
        channelId: notice.channel ?? 'updates',
        ...(notice.tag ? { tag: notice.tag } : {}),
      },
    },
    apns: {
      headers: { 'apns-expiration': String(Math.floor(Date.now() / 1000) + ttl) },
      payload: { aps: { sound: 'default', ...(notice.tag ? { 'thread-id': notice.tag } : {}) } },
    },
    webpush: {
      headers: { TTL: String(ttl) },
      ...(notice.tag ? { notification: { tag: notice.tag } } : {}),
      ...(appUrl ? { fcmOptions: { link: appUrl } } : {}),
    },
  };
}

const deadTokenErrors = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
]);

export function deadTokens(tokens, responses) {
  return tokens.filter((_, index) => deadTokenErrors.has(responses[index].error?.code));
}
