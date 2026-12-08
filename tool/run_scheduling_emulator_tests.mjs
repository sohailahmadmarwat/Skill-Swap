import { spawnSync } from 'node:child_process';

function run(command, args, { shell = false } = {}) {
  const result = spawnSync(command, args, {
    stdio: 'inherit',
    shell,
  });
  if (result.error) throw result.error;
  if (result.status !== 0) process.exit(result.status ?? 1);
}

run(process.execPath, ['tool/firebase_emulator_tests.mjs']);
run(process.platform === 'win32' ? 'flutter.bat' : 'flutter', [
  'drive',
  '--driver=test_driver/integration_test.dart',
  '--target=integration_test/scheduled_session_emulator_test.dart',
  '-d',
  'web-server',
  '--browser-name=chrome',
  '--driver-port=4444',
], { shell: process.platform === 'win32' });
