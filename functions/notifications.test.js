import assert from 'node:assert/strict';
import { test } from 'node:test';

import * as notices from './notifications.js';

const request = {
  senderUid: 'a',
  receiverUid: 'b',
  offeredSkill: 'Dart',
  requestedSkill: 'Design',
  status: 'pending',
};
const session = { participantUids: ['a', 'b'], proposedByUid: 'a', status: 'pending' };
const call = { callerUid: 'a', calleeUid: 'b', requestId: 'r', video: true, status: 'ringing' };

test('a new request notifies the receiver', () => {
  const notice = notices.requestCreated(request, 'Aisha');
  assert.equal(notice.to, 'b');
  assert.match(notice.body, /Aisha can teach you Dart and wants to learn Design/);
});

test('an answer notifies the sender; other edits notify nobody', () => {
  assert.equal(notices.requestAnswered(request, { ...request, status: 'accepted' }, 'B').to, 'a');
  assert.equal(notices.requestAnswered(request, { ...request, status: 'rejected' }, 'B').to, 'a');
  assert.equal(notices.requestAnswered(request, request, 'B'), null);
});

test('a message notifies the other student without revealing its text', () => {
  const notice = notices.messageCreated(
    { senderUid: 'a', text: 'my secret' },
    { participantUids: ['a', 'b'] },
    'r',
    'Aisha',
  );
  assert.equal(notice.to, 'b');
  assert.deepEqual(notice.data, { type: 'message', requestId: 'r' });
  assert.ok(!JSON.stringify(notice).includes('my secret'));
});

test('session changes notify the right students', () => {
  assert.equal(notices.sessionCreated(session, 'A').to, 'b');
  const to = (status) =>
    notices.sessionUpdated(session, { ...session, status }).map((notice) => notice.to);
  assert.deepEqual(to('accepted'), ['a']);
  assert.deepEqual(to('cancelled'), ['a', 'b']);
  assert.deepEqual(to('pending'), []);
});

test('calls expire quickly, and only an unanswered call counts as missed', () => {
  const ringing = notices.callCreated(call, 'A');
  assert.equal(ringing.to, 'b');
  assert.equal(notices.toFcmMessage(ringing, ['t']).android.ttl, 45_000);
  assert.equal(notices.callUpdated(call, { ...call, status: 'missed' }, 'A').to, 'b');
  assert.equal(notices.callUpdated(call, { ...call, status: 'declined' }, 'A'), null);
});

test('only tokens that no longer exist are removed', () => {
  const responses = [
    { success: true },
    { error: { code: 'messaging/registration-token-not-registered' } },
    { error: { code: 'messaging/internal-error' } },
  ];
  assert.deepEqual(notices.deadTokens(['x', 'y', 'z'], responses), ['y']);
});
