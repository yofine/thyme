import { readFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';

// Port zero binds only a random loopback port. Neither API keys nor user data
// are needed for a real two-process cold restart on a sandbox's local disk.
export async function verify(box) {
  const archive = await readFile(new URL('../../ios/Starlight/agent-runtime.tar.gz', import.meta.url));
  const digest = createHash('sha256').update(archive).digest('hex');
  const dir = (await box.commands.run('mktemp -d /tmp/thyme-verify.XXXXXXXXXX')).stdout.trim();
  if (!/^\/tmp\/thyme-verify\.[A-Za-z0-9]{10}$/.test(dir)) throw new Error();
  try {
    const step = 16 * 1024 * 1024;
    for (let offset = 0; offset < archive.length; offset += step) {
      console.log('Uploading part', offset / step + 1);
      await box.files.write(dir + '/part' + String(offset / step).padStart(3, '0'), archive.subarray(offset, offset + step), { requestTimeoutMs: 120000 });
    }
    await box.files.write(dir + '/probe.mjs', await readFile(new URL('./probe.mjs', import.meta.url)));
    console.log('Checking archive, installing and restarting…');
    await box.commands.run(`set -eu
      cd ${dir}
      cat part* > runtime.tar.gz
      echo '${digest}  runtime.tar.gz' | sha256sum -c -
      tar xzf runtime.tar.gz
      timeout 160 sh install.sh > install.log 2>&1
      timeout 30 node/bin/node probe.mjs`, { timeoutMs: 210000 });
    console.log('Verified profile, Pi Durable SQLite restart, history and credential isolation.');
  } catch (error) {
    const report = await box.commands.run(`cd ${dir}
      test ! -e runtime.tar.gz || echo archive
      test ! -e install.sh || echo unpacked
      test ! -e node/bin/node || node/bin/node -v
      test ! -e install.log || grep -Eo '^npm (ERR!|error) code [A-Z_0-9]+' install.log | head
      test ! -e node_modules/@earendil-works/pi-durable || echo installed`).catch(() => null);
    console.error('Progress', report?.stdout, error.exitCode, error.stderr?.match(/(?:Error|AssertionError|TypeError|SyntaxError|ERR_[A-Z_]+|probe.mjs:\d+|HTTP \d+)/g)?.slice(0, 6));
    throw error;
  } finally {
    await box.commands.run(`rm -rf -- ${dir} && test ! -e ${dir}`);
    console.log('Temporary directory removed.');
  }
}
