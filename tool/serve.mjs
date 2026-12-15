// Opens the already built web app on this computer. Data is saved in the live
// Firebase project. Started by run_local.bat.
import { exec } from 'node:child_process';
import { createReadStream, existsSync, statSync } from 'node:fs';
import { createServer } from 'node:http';
import { extname, join, resolve, sep } from 'node:path';

const root = resolve('build/web');
// "localhost", not 127.0.0.1: Firebase allows Google sign-in from it.
const address = 'http://localhost:5000/';
const types = {
  '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png',
  '.jpg': 'image/jpeg', '.otf': 'font/otf', '.ttf': 'font/ttf',
};

const server = createServer((request, response) => {
  let file = join(root, decodeURIComponent(new URL(request.url, address).pathname));
  if (!file.startsWith(root + sep) || !existsSync(file) || !statSync(file).isFile()) {
    file = join(root, 'index.html');
  }
  response.setHeader('Content-Type', types[extname(file)] ?? 'application/octet-stream');
  response.setHeader('Cache-Control', 'no-cache');
  createReadStream(file).pipe(response);
});
server.on('error', (error) => {
  console.error(error.code === 'EADDRINUSE'
    ? `SkillSwap is already running. Open ${address}`
    : error.message);
  process.exitCode = 1;
});
server.listen(5000, 'localhost', () => {
  console.log(`\n  SkillSwap is running: ${address}\n`
    + '  Data is saved in your Firebase project.\n'
    + '  For a second user, open the same address in an incognito window.\n'
    + '  Close this window to stop.\n');
  if (process.platform === 'win32' && !process.env.NO_OPEN) exec(`start "" chrome ${address}`);
});
