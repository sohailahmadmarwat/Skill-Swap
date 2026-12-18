// Sends push notifications for SkillSwap, for free: Firebase itself only does
// this on its paid plan. The app reports "I just did this", signed with the
// user's Firebase ID token. Nothing in the report is trusted: what is sent, and
// to whom, comes from the document in Firestore.
import { documentPath, fromFirestore, noticeFor, toFcmMessage } from './notifications.js';
import { accessToken, verifyIdToken } from './google.js';

const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type',
  'Access-Control-Max-Age': '86400',
};
const reply = (status, body) => Response.json(body, { status, headers });

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers });
    if (request.method !== 'POST') return reply(405, { error: 'POST only' });

    const bearer = request.headers.get('Authorization')?.match(/^Bearer (.+)$/)?.[1];
    const uid = await verifyIdToken(bearer, env.FIREBASE_PROJECT_ID).catch(() => null);
    if (!uid) return reply(401, { error: 'Sign in first' });

    const event = await request.json().catch(() => null);
    const path = event && documentPath(event);
    if (!path) return reply(400, { error: 'Unknown event' });

    try {
      return reply(200, { sent: await notify(env, event, path, uid) });
    } catch (error) {
      console.error(error);
      return reply(502, { error: 'Not sent' });
    }
  },
};

async function notify(env, event, path, uid) {
  const token = await accessToken(JSON.parse(env.FIREBASE_SERVICE_ACCOUNT));
  const google = (url, options = {}) =>
    fetch(url, { ...options, headers: { Authorization: `Bearer ${token}` } });
  const database = 'https://firestore.googleapis.com/v1/' +
    `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;
  const read = async (documentName) => {
    const response = await google(`${database}/${documentName}`);
    if (response.status === 404) return null;
    if (!response.ok) throw new Error(`Firestore ${response.status}`);
    return fromFirestore((await response.json()).fields);
  };

  const [document, profile] = await Promise.all([read(path), read(`publicProfiles/${uid}`)]);
  const image = /^https:\/\//.test(profile?.photoPath ?? '') ? profile.photoPath : '';
  const sender = { name: profile?.displayName || 'A student', image };
  const notice = noticeFor(event, document, uid, sender);
  if (!notice) return 0;

  const list = await google(`${database}/users/${notice.to}/devices?pageSize=20`);
  if (!list.ok) throw new Error(`Firestore ${list.status}`);
  const devices = ((await list.json()).documents ?? []).map((device) => ({
    name: device.name,
    token: device.name.split('/').pop(),
    platform: fromFirestore(device.fields).platform,
  }));
  const results = await Promise.all(devices.map(async (device) => {
    const response = await google(
      `https://fcm.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/messages:send`,
      {
        method: 'POST',
        body: JSON.stringify({ message: toFcmMessage(notice, device, env.APP_URL) }),
      },
    );
    if (response.ok) return true;
    const problem = await response.text();
    console.warn(`FCM ${response.status}`);
    // The app was removed from this device.
    if (problem.includes('UNREGISTERED')) {
      await google(`https://firestore.googleapis.com/v1/${device.name}`, { method: 'DELETE' });
    }
    return false;
  }));
  return results.filter(Boolean).length;
}
