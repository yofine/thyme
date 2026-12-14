import { randomUUID } from 'node:crypto';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { readFile, readdir } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { createServer } from 'node:net';
import { setTimeout as sleep } from 'node:timers/promises';

const token = randomUUID();
const profile = { version: 1, provider: { name: 'Fixture', api: 'openai-completions', model: 'offline', vision: false },
  phone: ['reminders'], connectorNames: [] };
const credentials = { provider: { apiKey: randomUUID(), baseUrl: 'https://example.invalid' }, connectors: [] };
const id = randomUUID();
const history = [{ role: 'user', text: 'thyme' }, { role: 'assistant', text: 'hello' }];
let profileID;
for (const first of [true, false]) {
  const local = createServer().listen(0, '127.0.0.1');
  await once(local, 'listening');
  const port = local.address().port;
  await new Promise(resolve => local.close(resolve));
  const proc = spawn(process.execPath, ['dist/index.js'], { env: { HOST: '127.0.0.1', PORT: String(port),
    STARLIGHT_TOKEN: token, DATA_DIR: 'probe-data', RUNTIME_LOCATION: 'cloud-sandbox' }, stdio: ['ignore', 'ignore', 'inherit'] });
  const exited = once(proc, 'exit');
  const base = 'http://127.0.0.1:' + port + '/v1/';
  async function api(route, method, input) {
    const res = await fetch(base + route, { method, headers: { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' },
      body: JSON.stringify(input), signal: AbortSignal.timeout(3000) });
    if (!res.ok) throw new Error('HTTP ' + res.status);
    return res.json();
  }
  try {
    for (let i = 0; i < 100; ++i) {
      if (await fetch(base + 'health').then(r => r.ok, () => false)) break;
      await sleep(50);
    }
    assert.equal((await api('health', 'GET')).agent, 'Pi Durable');
    if (first) profileID = (await api('profile', 'PUT', profile)).profileID;
    const reply = await api('sessions', 'POST', { id, profileID, credentials, ...(first && { history }) });
    assert.deepEqual(reply.history, history);
  } finally {
    proc.kill('SIGTERM');
    assert.equal((await exited)[0], 0);
  }
}
for (const folder of ['probe-data/profiles', 'probe-data/' + id]) {
  for (const name of await readdir(folder)) {
    const bytes = await readFile(folder + '/' + name);
    assert.ok(!bytes.includes(credentials.provider.apiKey) && !bytes.includes(token));
  }
}
