import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { RuntimeSession } from '../src/runtime.js';

test('Pi only sees phone memories on the corresponding live turn, including queued turns and direct jobs',
  { timeout: 15000 }, async t => {
    const dir = await mkdtemp(join(tmpdir(), 'thyme-memory-'));
    const calls: string[] = [];
    let unblock!: () => void;
    const gate = new Promise<void>(resolve => { unblock = resolve; });
    t.mock.method(globalThis, 'fetch', async (_: unknown, init: RequestInit) => {
      const input = JSON.parse(String(init.body));
      calls.push(JSON.stringify(input.messages));
      if (calls.length === 1) await gate;
      const event = (delta: unknown, finish_reason: string | null) =>
        'data: ' + JSON.stringify({ id: 'example', object: 'chat.completion.chunk', created: 1, model: 'demo',
          choices: [{ index: 0, delta, finish_reason }] }) + '\n\n';
      return new Response(event({ role: 'assistant', content: '收到' }, null) + event({}, 'stop') + 'data: [DONE]\n\n',
        { headers: { 'Content-Type': 'text/event-stream' } });
    });
    const session = await RuntimeSession.create({
      provider: { name: 'demo', api: 'openai-completions', baseUrl: 'https://example.invalid/v1',
        model: 'demo', apiKey: 'fixture', vision: false }, phone: [], connectors: [],
    }, dir);
    t.after(async () => {
      unblock();
      if (!session.closed) await session.close();
      await rm(dir, { recursive: true, force: true });
    });
    async function wait(test: () => boolean) {
      for (let i = 0; i < 350; i++) { if (test()) return; await delay(10); }
      assert.fail(JSON.stringify(session.snapshot()));
    }
    await assert.rejects(session.prompt('invalid', [], 'invalid', true, ['X'.repeat(241)]), /记忆格式/);
    await session.prompt('点什么咖啡', [], 'first', true, ['A-private-oat']);
    await wait(() => calls.length === 1);
    await session.prompt('写点东西', [], 'second', true, ['B-private-style']);
    unblock();
    await wait(() => calls.length === 2 && !session.busy);
    assert.match(calls[0], /A-private-oat/);
    assert.doesNotMatch(calls[0], /B-private-style/);
    assert.match(calls[1], /B-private-style/);
    assert.doesNotMatch(calls[1], /A-private-oat/);
    await session.prompt('点什么咖啡', [], 'third', true);
    await wait(() => calls.length === 3 && !session.busy);
    assert.doesNotMatch(calls[2], /-private-/);
    await session.prompt('请制作一个关于春天的 PPT', [], 'slides', true, ['C-private-slides']);
    await wait(() => calls.length >= 5 && !session.busy && !session.background);
    assert.match(calls[3], /C-private-slides/);
    assert.doesNotMatch(calls[4], /-private-/);
    assert.doesNotMatch(JSON.stringify([session.events, session.snapshot()]), /-private-/);
    await session.close();
    assert.equal((await readFile(join(dir, session.id, 'pi.sqlite'))).includes('-private-'), false);
  });
