// Firebase ID tokens and Google access tokens, with the Web Crypto API only.

const algorithm = { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' };
const keysUrl =
  'https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com';

// Kept while the Worker stays in memory, to save time and requests.
let keys = { expires: 0, list: [] };
let access = { expires: 0, token: '' };

const toBase64Url = (bytes) =>
  btoa(String.fromCharCode(...new Uint8Array(bytes)))
    .replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
const encode = (value) => toBase64Url(new TextEncoder().encode(JSON.stringify(value)));
const fromBase64 = (text) =>
  Uint8Array.from(atob(text.replaceAll('-', '+').replaceAll('_', '/')), (c) => c.charCodeAt(0));
const decode = (part) => JSON.parse(new TextDecoder().decode(fromBase64(part)));

async function publicKeys() {
  if (keys.expires > Date.now()) return keys.list;
  const response = await fetch(keysUrl);
  if (!response.ok) throw new Error(`Google keys ${response.status}`);
  const maxAge = Number(response.headers.get('Cache-Control')?.match(/max-age=(\d+)/)?.[1] ?? 300);
  keys = { expires: Date.now() + maxAge * 1000, list: (await response.json()).keys };
  return keys.list;
}

/** The user ID of a valid token of a verified account. Throws otherwise. */
export async function verifyIdToken(token, projectId, now = Date.now()) {
  const [header, payload, signature] = token.split('.');
  const { alg, kid } = decode(header);
  const key = (await publicKeys()).find((item) => item.kid === kid);
  if (alg !== 'RS256' || !key) throw new Error('Unknown key');
  const valid = await crypto.subtle.verify(
    algorithm,
    await crypto.subtle.importKey('jwk', key, algorithm, false, ['verify']),
    fromBase64(signature),
    new TextEncoder().encode(`${header}.${payload}`),
  );
  const claims = decode(payload);
  if (
    !valid ||
    claims.aud !== projectId ||
    claims.iss !== `https://securetoken.google.com/${projectId}` ||
    !(claims.exp * 1000 > now) ||
    claims.email_verified !== true ||
    !claims.sub
  ) {
    throw new Error('Invalid token');
  }
  return claims.sub;
}

export async function accessToken(account) {
  if (access.expires > Date.now()) return access.token;
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${encode({ alg: 'RS256', typ: 'JWT' })}.${encode({
    iss: account.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging ' +
      'https://www.googleapis.com/auth/datastore',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  })}`;
  const key = await crypto.subtle.importKey(
    'pkcs8',
    fromBase64(account.private_key.replace(/-----[^-]+-----|\s/g, '')),
    algorithm,
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign(algorithm, key, new TextEncoder().encode(unsigned));
  const response = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${unsigned}.${toBase64Url(signature)}`,
    }),
  });
  if (!response.ok) throw new Error(`Google sign-in ${response.status}`);
  const { access_token: token, expires_in: seconds } = await response.json();
  access = { token, expires: Date.now() + (seconds - 300) * 1000 };
  return token;
}
