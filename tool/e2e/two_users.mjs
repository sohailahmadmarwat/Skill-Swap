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
  return { name, email, uid: account.localId };
}

const aisha = await createStudent('Aisha', 'Dart', 'Design');
const bilal = await createStudent('Bilal', 'Design', 'Dart');

const admin = await createStudent('Noor', 'Maths', 'Guitar');
await post(`${docs}/admins/${admin.uid}`, { fields: { role: { stringValue: 'admin' } } }, 'PATCH');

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
  // Lets the test look at what a call really sends and releases.
  await context.addInitScript(() => {
    window.calls = [];
    window.captured = [];
    const Peer = window.RTCPeerConnection;
    window.RTCPeerConnection = class extends Peer {
      constructor(...options) {
        super(...options);
        window.calls.push(this);
      }
    };
    for (const name of ['getUserMedia', 'getDisplayMedia']) {
      const capture = navigator.mediaDevices[name].bind(navigator.mediaDevices);
      navigator.mediaDevices[name] = async (options) => {
        const stream = await capture(options);
        window.captured.push(...stream.getTracks());
        return stream;
      };
    }
  });
  // Firebase's test banner covers the bottom navigation.
  await context.addInitScript(() => addEventListener('DOMContentLoaded', () => {
    const style = document.createElement('style');
    style.textContent = '.firebase-emulator-warning { display: none !important; }';
    document.head.append(style);
  }));
  // After a refresh, release builds check the saved sign-in with Firebase
  // before the app can point it at the emulator.
  await context.route(/^https:\/\/(identitytoolkit|securetoken)\.googleapis\.com\//, async (route) => {
    const url = route.request().url().replace('https://', 'http://127.0.0.1:9099/');
    if (process.env.E2E_VERBOSE) console.log(`[${student.name}] to emulator: ${url}`);
    await route.fulfill({ response: await route.fetch({ url }) });
  });
  const page = await context.newPage();
  page.setDefaultTimeout(60_000);
  page.on('pageerror', (error) => problems.push(`${student.name}: ${error.message}`));
  page.on('console', (message) => {
    if (process.env.E2E_VERBOSE || /not loaded|error/i.test(message.text())) {
      console.log(`[${student.name}] ${message.text()}`);
    }
  });
  student.page = page;
  await page.goto('http://127.0.0.1:5055/');
  await press(student, /get started/i);
  const inputs = page.locator('input');
  await inputs.nth(0).waitFor();
  await page.waitForTimeout(1200);
  await fill(page, inputs.nth(0), student.email);
  await fill(page, inputs.nth(1), password);
  await press(student, /^log in$/i);
  await button(student, /open navigation menu/i).waitFor();
}

// A slow page can drop the first characters, so check what was typed.
async function fill(page, input, text) {
  for (let attempt = 0; attempt < 3; attempt++) {
    await input.click();
    await page.waitForTimeout(300);
    await page.keyboard.press('Control+A');
    await page.keyboard.type(text, { delay: 20 });
    await page.waitForTimeout(300);
    if (await input.inputValue() === text) return;
  }
  throw new Error(`Could not type "${text}"`);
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

// Every control needs a name for screen readers and a 48 by 48 tap area.
const weak = new Set();
async function audit({ page }, screen) {
  const largest = new Map();
  for (let scroll = 0; scroll < 6; scroll++) {
    const found = await page.evaluate(() => {
      const roles = '[flt-tappable],[role=button],[role=tab],[role=checkbox],[role=switch],[role=radio]';
      const all = [];
      const visit = (node) => {
        for (const element of node.querySelectorAll('*')) {
          if (element.shadowRoot) visit(element.shadowRoot);
          if (!element.matches(roles)) continue;
          const box = element.getBoundingClientRect();
          if (box.width < 1 || box.height < 1 || box.bottom < 1 || box.top > innerHeight - 1) continue;
          const name = (element.getAttribute('aria-label') || element.textContent || '').trim();
          // A list cuts off its last item at the side of the screen.
          if (box.right > innerWidth - 24 && box.width < 48) continue;
          all.push([name.replace(/\s+/g, ' ').slice(0, 60), Math.round(box.width), Math.round(box.height)]);
        }
      };
      visit(document);
      return all;
    });
    for (const [name, width, height] of found) {
      const key = name || `(no name) ${width}x${height}`;
      const before = largest.get(key) ?? [0, 0];
      // Scrolling cuts controls off at the edges, so the largest size counts.
      largest.set(key, [Math.max(before[0], width), Math.max(before[1], height)]);
    }
    await page.mouse.move(206, 500);
    await page.mouse.wheel(0, 450);
    await page.waitForTimeout(400);
  }
  assert.ok(largest.size > 0, `${screen}: no controls found`);
  for (const [name, [width, height]] of largest) {
    if (name.startsWith('(no name)') || width < 48 || height < 48) {
      weak.add(`${screen}: ${name} ${width}x${height}`);
    }
  }
  await page.screenshot({ path: join(shots, `audit-${screen.replace(/\W+/g, '-')}.png`) });
  console.log(`  checked ${screen}: ${largest.size} controls`);
}
async function visit(student, address) {
  await student.page.evaluate((to) => { location.hash = to; }, address);
  await student.page.waitForTimeout(3000);
  await audit(student, address);
}

let step = '';
async function check(name, run) {
  step = name;
  const started = Date.now();
  await run();
  console.log(`PASS ${name} (${((Date.now() - started) / 1000).toFixed(1)}s)`);
}

async function type(student, text) {
  const input = student.page.locator('input, textarea').last();
  await fill(student.page, input, text);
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
    await seen(bilal, /aisha wants to swap skills with you/i);
    await shot(bilal, '3-alert');
    await press(bilal, /^view$/i);
    await press(bilal, /^accept$/i);
    await seen(bilal, /no messages yet/i);
  });

  await check('Aisha refreshes, keeps her place and opens the chat', async () => {
    await press(aisha, /view my requests/i);
    await aisha.page.getByRole('tab', { name: /outgoing/i }).waitFor();
    await aisha.page.waitForURL(/swap-requests/);
    await aisha.page.reload();
    await aisha.page.getByRole('tab', { name: /outgoing/i }).click();
    await press(aisha, /open chat/i);
    await seen(aisha, /no messages yet/i);
  });

  await check('a privacy link opens without signing in', async () => {
    const page = await (await browser.newContext()).newPage();
    await page.goto('http://127.0.0.1:5055/#/privacy');
    await page.getByText(/last updated/i).first().waitFor({ timeout: 60_000 });
    await page.context().close();
  });

  await check('messages arrive both ways', async () => {
    await press(bilal, /^back$/i);
    await type(aisha, 'Hello Bilal');
    await press(aisha, /send message/i);
    // Bilal is elsewhere: the chat list shows the message, and the chat opens.
    await seen(bilal, /aisha: hello bilal/i);
    await shot(bilal, '4-message-alert');
    await press(bilal, /^view$/i);
    await seen(aisha, /^read$|read/i);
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
    // The first request is a signed-in lookup; the one with a token is the file.
    const request = bilal.page.context().waitForEvent('request', (r) => /chat_media.*token=/.test(r.url()));
    await press(bilal, /lesson plan\.docx/i);
    const url = (await request).url();
    const received = Buffer.from(await (await fetch(url)).arrayBuffer());
    assert.ok(received.equals(bytes), `received: ${received.toString().slice(0, 200)}`);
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
    await press(aisha, /send voice message/i);
    await press(bilal, /play voice message/i);
    await button(bilal, /pause voice message/i).waitFor();
    await shot(bilal, '6-voice');
  });

  await check('a video call connects and shows both cameras', async () => {
    await press(aisha, /^call bilal/i);
    await press(aisha, /^video call$/i);
    await seen(bilal, /incoming video call/i);
    await shot(bilal, '7-incoming');
    await press(bilal, /^accept$/i);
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
  });

  const sending = ({ page }) => page.evaluate(async () => {
    const sender = window.calls.at(-1).getSenders().find((item) => item.track?.kind === 'video');
    const [encoding] = sender.getParameters().encodings;
    const stats = [...(await sender.getStats()).values()].find((item) => item.type === 'outbound-rtp');
    const source = sender.track.getSettings();
    return {
      source: `${source.width}x${source.height}`, sent: `${stats.frameWidth}x${stats.frameHeight}`,
      maxBitrate: encoding.maxBitrate, maxFramerate: encoding.maxFramerate,
      limit: stats.qualityLimitationReason, fps: stats.framesPerSecond, kbps: Math.round(stats.targetBitrate / 1000),
    };
  });

  await check('the camera and a shared screen are sent sharply', async () => {
    await aisha.page.waitForTimeout(5000);
    const camera = await sending(aisha);
    console.log('  camera', JSON.stringify(camera));
    assert.equal(camera.source, '1280x720');
    assert.ok(camera.maxBitrate <= 1_200_000, 'the camera uses too much data');
    assert.ok(camera.maxFramerate <= 24);
    // Once the fast connection is measured, the picture is at least 540p.
    assert.ok(Math.min(...camera.sent.split('x').map(Number)) >= 540, `blurred to ${camera.sent}`);
    await press(aisha, /^share screen$/i);
    await seen(bilal, /aisha is sharing their screen/i);
    await aisha.page.waitForTimeout(6000);
    const screen = await sending(aisha);
    console.log('  screen', JSON.stringify(screen));
    assert.ok(screen.maxFramerate <= 15, 'fewer pictures, with more data in each');
    const shortSide = Math.min(...screen.sent.split('x').map(Number));
    const captured = Math.min(...screen.source.split('x').map(Number));
    assert.ok(shortSide >= Math.min(720, captured) - 2, `blurred to ${screen.sent}`);
    await shot(bilal, '9-screen');
    await press(aisha, /^stop sharing$/i);
    await aisha.page.waitForTimeout(1500);
    const after = await sending(aisha);
    console.log('  camera again', JSON.stringify(after));
    assert.ok(after.maxBitrate <= 1_200_000);
  });

  await check('a slow connection gets a smaller picture, not a stuck one', async () => {
    const network = await aisha.page.context().newCDPSession(aisha.page);
    const speed = (bits) => network.send('Network.emulateNetworkConditions', {
      offline: false, latency: 60, downloadThroughput: bits / 8, uploadThroughput: bits / 8,
      packetQueueLength: 50,
    });
    await network.send('Network.enable');
    await speed(450_000);
    let slow;
    for (let i = 0; i < 15; i++) {
      await aisha.page.waitForTimeout(2000);
      slow = await sending(aisha);
      if (slow.maxBitrate <= 400_000) break;
    }
    console.log('  slow camera', JSON.stringify(slow));
    assert.ok(slow.maxBitrate <= 400_000, 'still sends more than the connection can carry');
    assert.ok(slow.fps >= 8, 'the picture is stuck');
    await network.send('Network.emulateNetworkConditions', {
      offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1,
    });
    await network.detach();
  });

  await check('ending a call stops sound and cameras at once on both sides', async () => {
    await button(aisha, /^end call$/i).waitFor();
    await aisha.page.waitForTimeout(1200);
    const live = ({ page }) => page.evaluate(() =>
      window.captured.filter((track) => track.readyState === 'live').length +
      window.calls.filter((call) => call.connectionState !== 'closed').length);
    // Saving the result hangs, as on a very slow connection.
    await aisha.page.context().route(/127\.0\.0\.1:8180/, () => {});
    await button(aisha, /^end call$/i).click();
    await aisha.page.waitForTimeout(500);
    assert.equal(await live(aisha), 0, 'the caller still sends');
    await seen(bilal, /call ended/i);
    await aisha.page.context().unroute(/127\.0\.0\.1:8180/);
    await bilal.page.waitForTimeout(500);
    assert.equal(await live(bilal), 0, 'the other side still sends');
  });

  await check('controls are named and large enough on every screen', async () => {
    await audit(aisha, 'call ended');
    await press(aisha, /^close$/i);
    await button(aisha, /send a photo, video or document/i).waitFor();
    await seen(aisha, /^video call/i);
    await audit(aisha, 'chat');
    for (const address of ['/home', '/search', '/match', '/swap-requests', '/schedule',
      '/messages', '/notifications', '/my-profile', '/edit-profile', '/rating', '/account', '/privacy']) {
      await visit(aisha, address);
    }
    // E2E_WIDE=1 also takes pictures at computer size, to compare the widths.
    if (process.env.E2E_WIDE) {
      await aisha.page.setViewportSize({ width: 1280, height: 800 });
      for (const address of ['/home', '/search', '/messages', '/my-profile', '/swap-requests',
        '/schedule', '/match', '/edit-profile', '/rating', '/account']) {
        await aisha.page.evaluate((to) => { location.hash = to; }, address);
        await aisha.page.waitForTimeout(2500);
        await shot(aisha, `wide${address.replace('/', '-')}`);
      }
    }
    const visitor = { name: 'Visitor', page: await (await browser.newContext({
      viewport: { width: 412, height: 915 },
    })).newPage() };
    await visitor.page.goto('http://127.0.0.1:5055/');
    await button(visitor, /get started/i).waitFor({ timeout: 60_000 });
    await audit(visitor, 'welcome');
    await press(visitor, /get started/i);
    await button(visitor, /^log in$/i).waitFor();
    await audit(visitor, 'log in');
    await press(visitor, /^sign up$/i);
    await visitor.page.waitForTimeout(1200);
    await audit(visitor, 'sign up');
    await openAs(admin);
    await visit(admin, '/admin');
    const tabs = await admin.page.getByRole('tab').count();
    assert.ok(tabs > 0, 'the admin dashboard did not open');
    for (let tab = 1; tab < tabs; tab++) {
      await admin.page.getByRole('tab').nth(tab).click();
      await admin.page.waitForTimeout(1200);
      await audit(admin, `/admin tab ${tab + 1}`);
    }
    assert.deepEqual([...weak], [], 'small or unnamed controls');
  });

  assert.deepEqual(problems, [], 'browser errors');
  console.log('Two-user test passed.');
} catch (error) {
  console.error(`FAIL ${step}\n${error.stack}`);
  for (const student of [aisha, bilal, admin]) {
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
