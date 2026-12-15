import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import { logger, setGlobalOptions } from 'firebase-functions';
import { onDocumentCreated, onDocumentUpdated } from 'firebase-functions/firestore';

import * as notices from './notifications.js';

initializeApp();
setGlobalOptions({ maxInstances: 10 });

const db = getFirestore();
const appUrl = process.env.APP_URL || `https://${process.env.GCLOUD_PROJECT}.web.app`;

async function nameOf(uid) {
  const profile = await db.doc(`publicProfiles/${uid}`).get();
  return profile.get('displayName') || 'A student';
}

async function notify(notice) {
  if (!notice?.to) return;
  const devices = await db.collection(`users/${notice.to}/devices`).get();
  if (devices.empty) return;
  const tokens = devices.docs.slice(0, 500).map((device) => device.id);
  const result = await getMessaging().sendEachForMulticast(
    notices.toFcmMessage(notice, tokens, appUrl),
  );
  const dead = notices.deadTokens(tokens, result.responses);
  await Promise.all(dead.map((token) => db.doc(`users/${notice.to}/devices/${token}`).delete()));
  logger.info('Notification sent', {
    type: notice.data.type,
    delivered: result.successCount,
    failed: result.failureCount,
  });
}

export const onRequestCreated = onDocumentCreated('swapRequests/{id}', async (event) => {
  const request = event.data.data();
  await notify(notices.requestCreated(request, await nameOf(request.senderUid)));
});

export const onRequestUpdated = onDocumentUpdated('swapRequests/{id}', async (event) => {
  const after = event.data.after.data();
  await notify(
    notices.requestAnswered(event.data.before.data(), after, await nameOf(after.receiverUid)),
  );
});

export const onMessageCreated = onDocumentCreated(
  'conversations/{requestId}/messages/{messageId}',
  async (event) => {
    const { requestId } = event.params;
    const message = event.data.data();
    const conversation = await db.doc(`conversations/${requestId}`).get();
    if (!conversation.exists) return;
    await notify(
      notices.messageCreated(
        message,
        conversation.data(),
        requestId,
        await nameOf(message.senderUid),
      ),
    );
  },
);

export const onSessionCreated = onDocumentCreated('scheduledSessions/{id}', async (event) => {
  const session = event.data.data();
  await notify(notices.sessionCreated(session, await nameOf(session.proposedByUid)));
});

export const onSessionUpdated = onDocumentUpdated('scheduledSessions/{id}', async (event) => {
  await Promise.all(
    notices
      .sessionUpdated(event.data.before.data(), event.data.after.data())
      .map(notify),
  );
});

export const onCallCreated = onDocumentCreated('calls/{id}', async (event) => {
  const call = event.data.data();
  await notify(notices.callCreated(call, await nameOf(call.callerUid)));
});

export const onCallUpdated = onDocumentUpdated('calls/{id}', async (event) => {
  const after = event.data.after.data();
  await notify(
    notices.callUpdated(event.data.before.data(), after, await nameOf(after.callerUid)),
  );
});
