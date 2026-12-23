// Two real browser sessions, two accounts, one swap: request, accept, chat,
// files, voice message and a video call, against the local Firebase emulators.
//
//   flutter build web --dart-define=USE_FIREBASE_EMULATORS=true -o build/web-e2e
//   npx firebase-tools emulators:exec --project demo-skillswap \
//     --only auth,firestore,storage "node tool/e2e/two_users.mjs"
//
// E2E_SKIP_FILES=1 leaves out files and voice messages, for emulator versions
// that refuse uploads.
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

  // The middle of a control, for holding and sliding.
  const middle = async (student, text) => {
    const target = await seen(student, text);
    await student.page.waitForTimeout(1200);
    const box = await target.boundingBox();
    return [box.x + box.width / 2, box.y + box.height / 2];
  };
  const go = async (student, address) => {
    await student.page.evaluate((to) => { location.hash = to; }, address);
    await student.page.waitForTimeout(2500);
  };
  const gone = ({ page }, text) => page.getByText(text).or(page.getByLabel(text)).first()
    .waitFor({ state: 'detached', timeout: 15_000 });
  const slide = async (student, text) => {
    const [x, y] = await middle(student, text);
    await student.page.mouse.move(x + 120, y);
    await student.page.mouse.down();
    await student.page.mouse.move(x - 170, y, { steps: 15 });
    await student.page.mouse.up();
  };

  await check('two ticks when the other student is online, coloured when read', async () => {
    await go(bilal, '/home');
    // In accessibility mode a text box keeps its old focus after Send.
    await aisha.page.mouse.click(200, 400);
    await type(aisha, 'Are you online');
    await press(aisha, /send message/i);
    await seen(aisha, /delivered/i);
    await shot(aisha, 'new-1-delivered');
    await go(aisha, '/messages');
    await seen(aisha, /delivered/i);
    await shot(aisha, 'new-2-list-ticks');
  });

  await check('holding a chat deletes it for one student, a new message brings it back', async () => {
    await go(bilal, '/messages');
    const [x, y] = await middle(bilal, /are you online/i);
    await bilal.page.mouse.move(x, y);
    await bilal.page.mouse.down();
    await bilal.page.waitForTimeout(900);
    await bilal.page.mouse.up();
    await shot(bilal, 'new-3-hold');
    await press(bilal, /delete chat/i);
    await seen(bilal, /delete this chat\?/i);
    await press(bilal, /^delete chat$/i);
    await gone(bilal, /are you online/i);
    await shot(bilal, 'new-4-deleted');
    // Still gone after a refresh, and still there for the other student.
    await bilal.page.reload();
    await seen(bilal, /no chats here/i);
    await seen(aisha, /are you online/i);
    await press(aisha, /are you online/i);
    await seen(aisha, /hello bilal/i);
    await type(aisha, 'Back again');
    await press(aisha, /send message/i);
    await press(bilal, /back again/i);
    await button(bilal, /send a photo, video or document/i).waitFor();
    await seen(bilal, /back again/i);
    assert.equal(await bilal.page.getByText(/hello bilal/i).count(), 0, 'deleted messages came back');
    await shot(bilal, 'new-5-back');
  });

  await check('notifications: slide, undo, clear all', async () => {
    const text = /bilal accepted your request/i;
    await go(aisha, '/notifications');
    await slide(aisha, text);
    await seen(aisha, /notification cleared/i);
    await shot(aisha, 'new-6-slid');
    await press(aisha, /^undo$/i);
    await seen(aisha, text);
    await press(aisha, /clear all notifications/i);
    await seen(aisha, /clear all notifications\?/i);
    await press(aisha, /^clear( all)?$/i);
    await seen(aisha, /no notifications yet/i);
    await aisha.page.reload();
    await seen(aisha, /no notifications yet/i);
    await shot(aisha, 'new-7-cleared');
  });

  await check('the theme is chosen in the Home header and stays after a refresh', async () => {
    const dark = async () => {
      const png = await bilal.page.screenshot({ clip: { x: 4, y: 400, width: 2, height: 2 } });
      return bilal.page.evaluate(async (data) => {
        const image = new Image();
        image.src = `data:image/png;base64,${data}`;
        await image.decode();
        const canvas = document.createElement('canvas');
        const paint = canvas.getContext('2d');
        paint.drawImage(image, 0, 0);
        const [r, g, b] = paint.getImageData(0, 0, 1, 1).data;
        return r + g + b < 384;
      }, png.toString('base64'));
    };
    const choose = async (option) => {
      await press(bilal, /light or dark theme/i);
      await bilal.page.waitForTimeout(800);
      await bilal.page.getByRole('menuitem', { name: option }).or(button(bilal, option)).first().click();
      await bilal.page.waitForTimeout(1500);
    };
    await go(bilal, '/home');
    await choose(/^dark/i);
    assert.equal(await dark(), true);
    await shot(bilal, 'new-8-dark');
    await bilal.page.reload();
    await button(bilal, /light or dark theme/i).waitFor();
    assert.equal(await dark(), true, 'the choice was forgotten');
    await choose(/^light/i);
    assert.equal(await dark(), false);
    await shot(bilal, 'new-9-light');
  });

  const logIn = async (student, email, secret) => {
    const inputs = student.page.locator('input');
    await button(student, /^log in$/i).waitFor();
    await student.page.waitForTimeout(1200);
    await fill(student.page, inputs.nth(0), email);
    await fill(student.page, inputs.nth(1), secret);
    await press(student, /^log in$/i);
    await button(student, /open navigation menu/i).waitFor();
  };
  const logOut = async (student) => {
    await go(student, '/home');
    await press(student, /open navigation menu/i);
    await shot(student, 'new-10-menu');
    await press(student, /^log out$/i);
    await seen(student, /log out of skillswap/i);
    await student.page.waitForTimeout(1200);
    await student.page.getByRole('button', { name: /^log out$/i }).last().click();
  };

  await check('the password and the email are changed in Settings', async () => {
    const next = 'another-password-456';
    await go(bilal, '/settings');
    await shot(bilal, 'new-11-settings');
    await press(bilal, /change password/i);
    const inputs = bilal.page.locator('input');
    await inputs.nth(2).waitFor();
    await fill(bilal.page, inputs.nth(0), 'wrong-password');
    await fill(bilal.page, inputs.nth(1), next);
    await fill(bilal.page, inputs.nth(2), next);
    await bilal.page.keyboard.press('Enter');
    await seen(bilal, /password is (not correct|incorrect|wrong)/i);
    await shot(bilal, 'new-12-wrong-password');
    await fill(bilal.page, inputs.nth(0), password);
    await press(bilal, /^change$/i);
    await seen(bilal, /password (was |is |has been )?changed/i);
    await logOut(bilal);
    await logIn(bilal, bilal.email, next);

    const email = `new-${bilal.email}`;
    await go(bilal, '/settings');
    await press(bilal, /change email/i);
    await inputs.nth(1).waitFor();
    await fill(bilal.page, inputs.nth(0), email);
    await fill(bilal.page, inputs.nth(1), next);
    await bilal.page.keyboard.press('Enter');
    await seen(bilal, /we sent a link/i);
    const { oobCodes } = await (await fetch(
      `http://127.0.0.1:9099/emulator/v1/projects/${projectId}/oobCodes`)).json();
    const mail = oobCodes.findLast((code) => code.requestType === 'VERIFY_AND_CHANGE_EMAIL');
    assert.ok(mail, 'no confirmation email');
    assert.ok((await fetch(mail.oobLink)).ok, 'the link did not work');
    await bilal.page.reload();
    await bilal.page.waitForTimeout(5000);
    await shot(bilal, 'new-13-after-link');
    if (await button(bilal, /open navigation menu|change email/i).count()) await logOut(bilal);
    else if (await button(bilal, /get started/i).count()) await press(bilal, /get started/i);
    await logIn(bilal, email, next);
    bilal.email = email;
    await shot(bilal, 'new-14-new-email');
    await go(bilal, '/messages');
    await press(bilal, /back again/i);
    await button(bilal, /send a photo, video or document/i).waitFor();
    await go(aisha, '/messages');
    await press(aisha, /back again/i);
    await button(aisha, /send a photo, video or document/i).waitFor();
  });

  if (!process.env.E2E_SKIP_FILES) {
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

  }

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
    // Newer Chrome versions (seen with 159) do not slow calls down any more.
    // The 60 ms delay asked for above shows whether this one did.
    const delay = await aisha.page.evaluate(async () => {
      const stats = [...(await window.calls.at(-1).getStats()).values()];
      return stats.find((item) => item.type === 'candidate-pair' && item.nominated)?.currentRoundTripTime;
    });
    if (delay < 0.05) {
      console.log('  NOT TESTED: this Chrome does not slow calls down');
      await network.detach();
      return;
    }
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
      '/messages', '/notifications', '/my-profile', '/edit-profile', '/rating', '/account', '/settings', '/privacy']) {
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
