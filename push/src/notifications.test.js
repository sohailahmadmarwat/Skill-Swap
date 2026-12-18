import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import { test } from 'node:test';

import worker from './index.js';
import { documentPath, fromFirestore, noticeFor, sessionTime, toFcmMessage } from './notifications.js';

const now = Date.parse('2026-12-18T10:00:00Z');
const updatedAt = '2026-12-18T09:59:30Z';
const sender = { name: 'Aisha', image: '' };
const notice = (type, document, uid = 'a', extra = {}) =>
  noticeFor({ type, id: 'r', ...extra }, { updatedAt, ...document }, uid, sender, now);

const request = { senderUid: 'a', receiverUid: 'b', status: 'pending' };
const session = {
  participantUids: ['a', 'b'],
  proposedByUid: 'a',
  status: 'pending',
  startsAt: '2026-12-20T11:30:00Z',
};
const call = { callerUid: 'a', calleeUid: 'b', requestId: 'r', video: true, status: 'ringing' };

test('requests and answers use the agreed wording', () => {
  assert.equal(notice('request', request).to, 'b');
  assert.equal(notice('request', request).body, 'Aisha wants to swap skills with you');
  const answer = (status) => notice('request_answered', { ...request, status }, 'b');
  assert.equal(answer('accepted').to, 'a');
  assert.equal(answer('accepted').body, 'Aisha accepted your request. Say hello!');
  assert.equal(answer('rejected').body, "Aisha can't swap right now");
  assert.equal(answer('pending'), null);
});

test('a message shows its sender and preview', () => {
  const result = notice('message', {
    participantUids: ['a', 'b'],
    lastMessage: { senderUid: 'a', text: 'Salam!' },
  });
  assert.deepEqual([result.to, result.title, result.body], ['b', 'Aisha', 'Salam!']);
  assert.deepEqual(result.data, { type: 'message', requestId: 'r' });
});

test('a session shows its local time', () => {
  assert.equal(sessionTime('2026-12-20T19:05:00Z', 300), '21 Dec at 12:05 AM');
  const result = notice('session', session, 'a', { offset: 300 });
  assert.equal(result.title, 'Session with Aisha on 20 Dec at 4:30 PM');
  assert.equal(result.to, 'b');
  assert.equal(notice('session', { ...session, status: 'cancelled' }, 'b').to, 'a');
});

test('nobody can report what somebody else did, or an old event', () => {
  assert.equal(notice('request', request, 'b'), null);
  assert.equal(notice('request_answered', { ...request, status: 'accepted' }, 'a'), null);
  assert.equal(notice('session', session, 'x'), null);
  assert.equal(notice('session', session, 'b'), null);
  assert.equal(notice('call', call, 'x'), null);
  assert.equal(
    notice('message', { participantUids: ['a', 'b'], lastMessage: { senderUid: 'a', text: 'x' } }, 'b'),
    null,
  );
  assert.equal(notice('request', { ...request, updatedAt: '2026-12-18T09:50:00Z' }), null);
  assert.equal(noticeFor({ type: 'request', id: 'r' }, null, 'a', sender, now), null);
});

test('only known events with a plain document ID are read', () => {
  assert.equal(documentPath({ type: 'call', id: 'abc_1' }), 'calls/abc_1');
  assert.equal(documentPath({ type: 'call', id: '../users/b' }), null);
  assert.equal(documentPath({ type: 'constructor', id: 'a' }), null);
  assert.equal(documentPath({ type: 'call' }), null);
});

test('Android rings by itself; other devices get a notification that expires', () => {
  const ringing = notice('call', call);
  const android = toFcmMessage(ringing, { token: 't', platform: 'android' });
  assert.equal(android.notification, undefined);
  assert.equal(android.android.ttl, '30s');
  assert.ok(Object.values(android.data).every((value) => typeof value === 'string'));
  assert.ok(toFcmMessage(ringing, { token: 't', platform: 'web' }).notification);
  assert.equal(notice('missed_call', { ...call, status: 'missed' }).body, 'Missed call from Aisha');
  assert.equal(notice('missed_call', { ...call, status: 'declined' }), null);
});

test('Firestore values are read', () => {
  assert.deepEqual(
    fromFirestore({
      list: { arrayValue: { values: [{ stringValue: 'a' }] } },
      empty: { arrayValue: {} },
      map: { mapValue: { fields: { n: { integerValue: '3' } } } },
      no: { booleanValue: false },
    }),
    { list: ['a'], empty: [], map: { n: 3 }, no: false },
  );
});

test('the Worker checks the sign-in, sends, and forgets removed devices', async () => {
  const google = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const account = generateKeyPairSync('rsa', { modulusLength: 2048 });
  const env = {
    FIREBASE_PROJECT_ID: 'demo',
    FIREBASE_SERVICE_ACCOUNT: JSON.stringify({
      client_email: 'push@demo',
      private_key: account.privateKey.export({ type: 'pkcs8', format: 'pem' }),
    }),
  };
  const part = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const tokenFor = async (claims) => {
    const unsigned = `${part({ alg: 'RS256', kid: 'k' })}.${part({
      aud: 'demo',
      iss: 'https://securetoken.google.com/demo',
      exp: Date.now() / 1000 + 600,
      email_verified: true,
      sub: 'a',
      ...claims,
    })}`;
    const { createSign } = await import('node:crypto');
    const signature = createSign('RSA-SHA256').update(unsigned).sign(google.privateKey, 'base64url');
    return `${unsigned}.${signature}`;
  };
  const sent = [];
  const deleted = [];
  const realFetch = globalThis.fetch;
  globalThis.fetch = async (url, options = {}) => {
    if (url.includes('/jwk/')) {
      return Response.json({ keys: [{ ...google.publicKey.export({ format: 'jwk' }), kid: 'k' }] });
    }
    if (url.includes('oauth2')) return Response.json({ access_token: 'x', expires_in: 3600 });
    if (url.includes('messages:send')) {
      const { message } = JSON.parse(options.body);
      if (message.token === 'old') return new Response('UNREGISTERED', { status: 404 });
      sent.push(message);
      return Response.json({});
    }
    if (options.method === 'DELETE') {
      deleted.push(url);
      return Response.json({});
    }
    if (url.includes('/swapRequests/r')) {
      return Response.json({
        fields: {
          senderUid: { stringValue: 'a' },
          receiverUid: { stringValue: 'b' },
          status: { stringValue: 'pending' },
          updatedAt: { timestampValue: new Date().toISOString() },
        },
      });
    }
    if (url.includes('/publicProfiles/a')) {
      return Response.json({ fields: { displayName: { stringValue: 'Aisha' } } });
    }
    if (url.includes('/users/b/devices')) {
      const device = (id) => ({
        name: `projects/demo/databases/(default)/documents/users/b/devices/${id}`,
        fields: { platform: { stringValue: 'android' } },
      });
      return Response.json({ documents: [device('new'), device('old')] });
    }
    throw new Error(`Unexpected ${url}`);
  };
  const post = (token, body = { type: 'request', id: 'r' }) =>
    worker.fetch(
      new Request('https://push.example', {
        method: 'POST',
        headers: token ? { Authorization: `Bearer ${token}` } : {},
        body: JSON.stringify(body),
      }),
      env,
    );
  try {
    assert.equal((await post(null)).status, 401);
    assert.equal((await post('a.b.c')).status, 401);
    assert.equal((await post(await tokenFor({ aud: 'other' }))).status, 401);
    assert.equal((await post(await tokenFor({ exp: 1 }))).status, 401);
    assert.equal((await post(await tokenFor({ email_verified: false }))).status, 401);
    const good = await tokenFor({});
    assert.equal((await post(`${good.slice(0, -8)}AAAAAAAA`)).status, 401);
    assert.equal((await post(good, { type: 'nope', id: 'r' })).status, 400);
    assert.deepEqual(await (await post(good)).json(), { sent: 1 });
    assert.equal(sent[0].notification.body, 'Aisha wants to swap skills with you');
    assert.equal(deleted.length, 1);
  } finally {
    globalThis.fetch = realFetch;
  }
});
