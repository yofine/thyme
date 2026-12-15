import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Desktop } from '../src/desktop.js';
import { Approvals } from '../src/approvals.js';

test('manual desktop validates input, preserves coordinates, and passive frames do not prolong its lease', async t => {
  t.mock.timers.enable({ apis: ['Date', 'setTimeout'], now: 1_000_000 });
  const calls: unknown[] = [];
  const desktop = new Desktop({ apiKey: 'fixture', apiUrl: 'https://example.test', domain: 'example.test', template: 'fixture' }, new Approvals(() => {}), () => {});
  (desktop as any).sandbox = {
    screenshot: async () => Buffer.from('explicit screenshot fixture'),
    leftClick: async (x: number, y: number) => calls.push(['click', x, y]),
    write: async (text: string) => calls.push(['type', text]),
    wait: async () => {}, kill: async () => { calls.push('kill'); },
  };
  (desktop as any).lifetimeDeadline = Date.now() + 1_800_000;
  try {
    const initial = await desktop.openManual();
    await assert.rejects(desktop.manualAction({ action: 'click', x: 1280, y: 0 }), /坐标/);
    await assert.rejects(desktop.manualAction({ action: 'press', text: 'arbitrary shell' }), /快捷键/);
    assert.equal(calls.length, 0);
    t.mock.timers.tick(20_000);
    const passive = await desktop.manualFrame();
    assert.equal(passive.idleExpiresAt, initial.idleExpiresAt);
    const clicked = await desktop.manualAction({ action: 'click', x: 640, y: 400 });
    assert.deepEqual(calls, [['click', 640, 400]]);
    assert.equal(clicked.idleExpiresAt, initial.idleExpiresAt + 20_000);
    await desktop.manualAction({ action: 'type', text: 'hello' });
    t.mock.timers.tick(899_999);
    assert.ok(desktop.manualActive);
    t.mock.timers.tick(2);
    await Promise.resolve(); await Promise.resolve();
    assert.ok(calls.includes('kill'));
    assert.equal(desktop.manualActive, false);
    await assert.rejects(desktop.manualAction({ action: 'click', x: 1, y: 1 }), /已释放/);
  } finally { await desktop.close(); t.mock.timers.reset(); }
});

test('shared desktop stays available across the former cap and releases the lock after 15 idle minutes', async t => {
  const { SharedDesktop } = await import('../src/shared-desktop.js');
  t.mock.timers.enable({ apis: ['Date', 'setTimeout'], now: 1_000_000 });
  const desktop = new Desktop(undefined, new Approvals(() => {}), () => {});
  const shared = new SharedDesktop();
  (desktop as any).sandbox = shared;
  t.mock.method(shared, 'screenshot', async () => Buffer.from('frame'));
  t.mock.method(shared, 'leftClick', async () => {});
  t.mock.method(shared, 'wait', async () => {});
  try {
    const first = await desktop.openManual();
    assert.equal(first.idleExpiresAt, Date.now() + 900_000);
    t.mock.timers.tick(700_000);
    const next = await desktop.manualAction({ action: 'click', x: 1, y: 2 });
    t.mock.timers.tick(899_999);
    assert.equal((await desktop.manualFrame()).idleExpiresAt, next.idleExpiresAt);
    t.mock.timers.tick(2);
    assert.equal(desktop.manualActive, false);
  } finally { await desktop.close(); t.mock.timers.reset(); }
});

test('touch input gets the next turn and invalidates stale agent clicks without blocking unrelated work', async () => {
  const { DesktopInput } = await import('../src/desktop.js');
  const input = new DesktopInput(15);
  let finish!: () => void;
  const active = new Promise<void>(resolve => { finish = resolve; });
  let started!: () => void;
  const ready = new Promise<void>(resolve => { started = resolve; });
  const calls: string[] = [];
  const [computer] = new Desktop(undefined, new Approvals(() => {}), () => {}).tools();
  const tool = input.coordinate({ ...computer, execute: async id => {
      calls.push(id);
      if (id === 'active') { started(); await active; }
      return { content: [], details: {} };
    } });
  const first = tool.execute('active', { action: 'observe' });
  await ready;
  const stale = assert.rejects(tool.execute('stale', { action: 'click' }), /重新观察/);
  const touch = input.user(async () => { calls.push('touch'); });
  finish();
  await first; await touch;
  const stop = new AbortController();
  const pending = tool.execute('cancelled', { action: 'screenshot' }, stop.signal);
  stop.abort();
  await assert.rejects(pending, { name: 'AbortError' });
  await stale;
  await tool.execute('fresh', { action: 'screenshot' });
  await tool.execute('click', { action: 'click' });
  assert.deepEqual(calls, ['active', 'touch', 'fresh', 'click']);
});
