import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { makeServer } from '../src/http.js';

test('reconnect snapshot includes partial text and cursor, then recovers the completed answer', async () => {
  let finish!: () => void;
  const gate = new Promise<void>(resolve => { finish = resolve; });
  const provider = createServer(async (req, res) => {
    for await (const _ of req) { /* consume body */ }
    res.writeHead(200, { 'Content-Type': 'text/event-stream' });
    const send = (content: string, reason: string | null = null) => res.write(`data: ${JSON.stringify({ id: 'reconnect', object: 'chat.completion.chunk', created: 1, model: 'test-model', choices: [{ index: 0, delta: { role: 'assistant', content }, finish_reason: reason }] })}\n\n`);
    send('前半段'); await gate; send('后半段', 'stop'); res.end('data: [DONE]\n\n');
  });
  await new Promise<void>(resolve => provider.listen(0, '127.0.0.1', resolve));
  const dir = await mkdtemp(join(tmpdir(), 'aha-reconnect-'));
  const token = 'owner-runtime-token-at-least-32-characters';
  const runtime = await makeServer(token, dir);
  await new Promise<void>(resolve => runtime.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${(runtime.server.address() as any).port}`;
  const api = (path: string, body?: unknown) => fetch(base + path, { method: body ? 'POST' : 'GET', headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }, body: body ? JSON.stringify(body) : undefined, signal: AbortSignal.timeout(10000) });
  try {
    const config = { provider: { name: 'Explicit reconnect fixture', api: 'openai-completions', baseUrl: `http://127.0.0.1:${(provider.address() as any).port}/v1`, model: 'test-model', apiKey: 'fixture', vision: false }, phone: [], connectors: [] };
    const { id } = await (await api('/v1/sessions', { config })).json() as any;
    await api(`/v1/sessions/${id}/prompt`, { text: '完整回复' });
    const first = await api(`/v1/sessions/${id}/events?after=0`);
    const reader = first.body!.getReader(); let received = '';
    while (!received.includes('前半段')) { const c = await reader.read(); assert.equal(c.done, false); received += new TextDecoder().decode(c.value); }
    await reader.cancel();
    const snapshot = await (await api('/v1/sessions', { id, config })).json() as any;
    assert.equal(snapshot.busy, true); assert.equal(snapshot.history.at(-1).text, '前半段');
    const resumed = await api(`/v1/sessions/${id}/events?after=${snapshot.lastEventId}`);
    const resumedReader = resumed.body!.getReader(); finish(); let tail = '';
    while (!tail.includes('"type":"complete"')) { const c = await resumedReader.read(); assert.equal(c.done, false); tail += new TextDecoder().decode(c.value); }
    await resumedReader.cancel();
    assert.ok(!tail.includes('前半段')); assert.ok(tail.includes('后半段'));
    const complete = await (await api('/v1/sessions', { id, config })).json() as any;
    assert.equal(complete.busy, false); assert.equal(complete.history.at(-1).text, '前半段后半段');
  } finally { finish(); await runtime.dispose(); provider.closeAllConnections(); await new Promise<void>(resolve => provider.close(() => resolve())); await rm(dir, { recursive: true, force: true }); }
});
