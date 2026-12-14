// Two real browser sessions, two accounts, one swap: request, accept, chat,
// files, voice message and a video call, against the local Firebase emulators.
//
//   flutter build web --dart-define=USE_FIREBASE_EMULATORS=true -o build/web-e2e
//   npx firebase-tools emulators:exec --project demo-skillswap \
//     --only auth,firestore,storage "node tool/e2e/two_users.mjs"
import assert from 'node:assert/strict';
import { createReadStream, existsSync, mkdirSync, statSync } from 'node:fs';
import { createServer } from 'node:http';
import { extname, join, resolve } from 'node:path';
import { chromium } from 'playwright-core';

const projectId = 'demo-skillswap';
const docs = `http://127.0.0.1:8180/v1/projects/${projectId}/databases/(default)/documents`;
const identity = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const root = resolve('build/web-e2e');
const shots = resolve(process.env.E2E_SHOTS ?? 'build/e2e-screenshots');
mkdirSync(shots, { recursive: true });

const types = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png',
  '.jpg': 'image/jpeg', '.otf': 'font/otf', '.ttf': 'font/ttf',
};
const server = createServer((request, response) => {
  const path = join(root, decodeURIComponent(new URL(request.url, 'http://x').pathname));
  const file = path.startsWith(root) && existsSync(path) && statSync(path).isFile()
    ? path
    : join(root, 'index.html');
  response.setHeader('Content-Type', types[extname(file)] ?? 'application/octet-stream');
  createReadStream(file).pipe(response);
});
await new Promise((done) => server.listen(5055, '127.0.0.1', done));

async function post(url, body, method = 'POST') {
  const response = await fetch(url, {
    method,
    headers: { Authorization: 'Bearer owner', 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const result = await response.json();
  assert.ok(response.ok, JSON.stringify(result));
  return result;
}

const password = 'test-password-123';
const list = (...values) => ({ arrayValue: { values: values.map((v) => ({ stringValue: v })) } });

async function createStudent(name, teach, learn) {
  const email = `${name.toLowerCase()}-${Date.now()}@example.test`;
  const account = await post(`${identity}/accounts:signUp?key=fake`, {
    email, password, returnSecureToken: true,
  });
  await post(`${identity}/projects/${projectId}/accounts:update`, {
    localId: account.localId, emailVerified: true,
  });
  const now = { timestampValue: new Date().toISOString() };
  await post(`${docs}/publicProfiles/${account.localId}`, {
    fields: {
      displayName: { stringValue: name },
      department: { stringValue: 'CS' },
      bio: { stringValue: '' },
      teachSkills: list(teach), learnSkills: list(learn),
      teachSkillKeys: list(teach.toLowerCase()), learnSkillKeys: list(learn.toLowerCase()),
      photoPath: { nullValue: null }, createdAt: now, updatedAt: now,
    },
  }, 'PATCH');
  return { name, email };
}

const aisha = await createStudent('Aisha', 'Dart', 'Design');
const bilal = await createStudent('Bilal', 'Design', 'Dart');

const browser = await chromium.launch({
  channel: 'chrome',
  args: [
    '--use-fake-device-for-media-stream',
    '--use-fake-ui-for-media-stream',
    '--autoplay-policy=no-user-gesture-required',
    // Lets two sessions on one computer find each other without mDNS.
    '--disable-features=WebRtcHideLocalIpsWithMdns',
  ],
});

const problems = [];
async function openAs(student) {
  const context = await browser.newContext({
    viewport: { width: 412, height: 915 },
    permissions: ['camera', 'microphone'],
  });
  // Firebase's test banner covers the bottom navigation.
  await context.addInitScript(() => addEventListener('DOMContentLoaded', () => {
    const style = document.createElement('style');
    style.textContent = '.firebase-emulator-warning { display: none !important; }';
    document.head.append(style);
  }));
  const page = await context.newPage();
  page.setDefaultTimeout(60_000);
  page.on('pageerror', (error) => problems.push(`${student.name}: ${error.message}`));
  page.on('console', (message) => {
    if (process.env.E2E_VERBOSE) console.log(`[${student.name}] ${message.text()}`);
  });
  student.page = page;
  await page.goto('http://127.0.0.1:5055/');
  await press(student, /get started/i);
  const inputs = page.locator('input');
  await inputs.nth(0).waitFor();
  await inputs.nth(0).click();
  await page.keyboard.type(student.email);
  await inputs.nth(1).click();
  await page.keyboard.type(password);
  await press(student, /^log in$/i);
  await seen(student, /menu/i).catch(() => {});
}

const button = ({ page }, name) => page.getByRole('button', { name }).first();
// Waits for page transitions, which ignore taps, before pressing.
const press = async (student, name) => {
  await button(student, name).waitFor();
  await student.page.waitForTimeout(1200);
  await button(student, name).click();
};
const seen = async ({ page }, text) => {
  const target = page.getByText(text).or(page.getByLabel(text)).first();
  await target.waitFor({ state: 'attached' });
  return target;
};
const shot = ({ page, name }, label) =>
  page.screenshot({ path: join(shots, `${label}-${name}.png`) });

let step = '';
async function check(name, run) {
  step = name;
  const started = Date.now();
  await run();
  console.log(`PASS ${name} (${((Date.now() - started) / 1000).toFixed(1)}s)`);
}

async function type(student, text) {
  const input = student.page.locator('input, textarea').last();
  await input.click();
  await student.page.keyboard.type(text);
}

try {
  await check('two students sign in', async () => {
    await openAs(aisha);
    await openAs(bilal);
    await shot(aisha, '1-home');
  });

  await check('Aisha finds Bilal and sends a request', async () => {
    await press(aisha, /^search/i);
    await press(aisha, /send request to bilal/i);
    await button(aisha, /send (swap )?request$/i).waitFor();
    await shot(aisha, '2-request');
    await press(aisha, /send (swap )?request/i);
    await seen(aisha, /request sent/i);
  });

  await check('Bilal is told live and accepts', async () => {
    await seen(bilal, /you have a new swap request/i);
    await shot(bilal, '3-alert');
    await press(bilal, /^view$/i);
    await press(bilal, /^accept$/i);
    await seen(bilal, /no messages yet/i);
  });

  await check('Aisha opens the chat', async () => {
    await aisha.page.goto('http://127.0.0.1:5055/#/swap-requests');
    await aisha.page.reload();
    await aisha.page.getByRole('tab', { name: /outgoing/i }).click();
    await press(aisha, /open chat/i);
    await seen(aisha, /no messages yet/i);
  });

  await check('messages arrive both ways', async () => {
    await type(aisha, 'Hello Bilal');
    await press(aisha, /send message/i);
    await seen(bilal, /hello bilal/i);
    await type(bilal, 'Hi Aisha');
    await press(bilal, /send message/i);
    await seen(aisha, /hi aisha/i);
  });

  const attach = async (student, option, file) => {
    await press(student, /send a photo, video or document/i);
    const chooser = student.page.waitForEvent('filechooser');
    await press(student, option);
    await (await chooser).setFiles(file);
    await press(student, /^send$/i);
  };

  await check('a Word document is sent and downloads unchanged', async () => {
    const bytes = Buffer.from('PK\u0003\u0004 pretend docx');
    await attach(aisha, /^document/i, {
      name: 'Lesson plan.docx',
      mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      buffer: bytes,
    });
    await (await seen(bilal, /lesson plan\.docx/i)).waitFor();
    const opened = bilal.page.context().waitForEvent('page');
    const response = bilal.page.context().waitForEvent('response', (r) => r.url().includes('chat_media'));
    await press(bilal, /lesson plan\.docx/i);
    const url = (await response).url();
    assert.deepEqual(Buffer.from(await (await fetch(url)).arrayBuffer()), bytes);
    await (await opened).close().catch(() => {});
  });

  await check('a photo is sent and shown', async () => {
    await attach(bilal, /^photo$/i, resolve('assets/images/logo.png'));
    await seen(aisha, /photo\. open full size/i);
    await shot(aisha, '4-chat');
  });

  await check('a video is previewed, sent and played', async () => {
    const clip = await aisha.page.evaluate(async () => {
      const canvas = document.createElement('canvas');
      canvas.width = 320;
      canvas.height = 180;
      const paint = canvas.getContext('2d');
      let frame = 0;
      const timer = setInterval(() => {
        paint.fillStyle = `hsl(${(frame += 8) % 360} 90% 50%)`;
        paint.fillRect(0, 0, 320, 180);
      }, 40);
      const recorder = new MediaRecorder(canvas.captureStream(25), { mimeType: 'video/webm' });
      const parts = [];
      recorder.ondataavailable = (event) => parts.push(event.data);
      const stopped = new Promise((done) => { recorder.onstop = done; });
      recorder.start();
      await new Promise((done) => setTimeout(done, 4000));
      recorder.stop();
      await stopped;
      clearInterval(timer);
      return [...new Uint8Array(await new Blob(parts).arrayBuffer())];
    });
    await attach(aisha, /^video/i, {
      name: 'clip.webm', mimeType: 'video/webm', buffer: Buffer.from(clip),
    });
    await press(bilal, /^video, .*tap to play/i);
    await bilal.page.waitForFunction(() => {
      const all = [];
      const visit = (node) => {
        for (const element of node.querySelectorAll('*')) {
          if (element.tagName === 'VIDEO') all.push(element);
          if (element.shadowRoot) visit(element.shadowRoot);
        }
      };
      visit(document);
      return all.some((v) => v.videoWidth === 320 && v.currentTime > 0.5);
    });
    await shot(bilal, '5-video');
    await press(bilal, /close video/i);
  });

  await check('a voice message is recorded, sent and played', async () => {
    await press(aisha, /record a voice message/i);
    await seen(aisha, /recording 0:0[2-9]/i);
    await shot(aisha, '5-recording');
    await press(aisha, /^send$/i);
    await press(bilal, /play voice message/i);
    await button(bilal, /pause voice message/i).waitFor();
    await shot(bilal, '6-voice');
  });

  await check('a video call connects and shows both cameras', async () => {
    await press(aisha, /^call bilal/i);
    await press(aisha, /^video call$/i);
    await seen(bilal, /incoming video call/i);
    await shot(bilal, '7-incoming');
    await press(bilal, /^answer$/i);
    await seen(aisha, /connected/i);
    await seen(bilal, /connected/i);
    for (const student of [aisha, bilal]) {
      // Frames are really arriving from the other browser.
      await student.page.waitForFunction(() => {
        const all = [];
        const visit = (node) => {
          for (const element of node.querySelectorAll('*')) {
            if (element.tagName === 'VIDEO') all.push(element);
            if (element.shadowRoot) visit(element.shadowRoot);
          }
        };
        visit(document);
        return all.filter((v) => v.videoWidth > 0 && v.currentTime > 0.5).length >= 2;
      });
      await shot(student, '8-call');
    }
    await press(aisha, /^end call$/i);
    await seen(bilal, /call ended/i);
  });

  assert.deepEqual(problems, [], 'browser errors');
  console.log('Two-user test passed.');
} catch (error) {
  console.error(`FAIL ${step}\n${error.stack}`);
  for (const student of [aisha, bilal]) {
    if (!student.page) continue;
    await shot(student, 'failure').catch(() => {});
    const text = await student.page
      .evaluate(() => [...document.querySelectorAll('flt-semantics, input, textarea')]
        .map((e) => [e.tagName, e.getAttribute('role'), e.getAttribute('aria-label'), e.children.length ? '' : e.textContent].filter(Boolean).join('|'))
        .filter((line) => line !== 'FLT-SEMANTICS').join('\n'))
      .catch(String);
    console.error(`--- ${student.name} sees:\n${text}`);
  }
  if (problems.length) console.error(problems.join('\n'));
  process.exitCode = 1;
} finally {
  await browser.close();
  server.close();
}
