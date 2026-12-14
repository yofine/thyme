import { spawn } from 'node:child_process';
import { mkdtemp, readFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';
import { CDPBridge } from '@jackwener/opencli/browser/cdp';
import { Type, type Static } from '@sinclair/typebox';
import type { Approvals } from './approvals.js';
import { checkURL } from './contracts.js';
import type { ToolDefinition } from './tool.js';

type Tab = { type: string; url: string; id: string; title: string };
const schema = Type.Object({
  action: Type.Union(['open','observe','click','fill','press','scroll','tabs','select','screenshot','close'].map(a => Type.Literal(a))),
  url: Type.Optional(Type.String({ maxLength: 4096 })),
  tab: Type.Optional(Type.String({ pattern: '^[a-fA-F0-9]{32}$' })),
  ref: Type.Optional(Type.Integer({ minimum: 1 })),
  text: Type.Optional(Type.String({ maxLength: 4000 })),
  direction: Type.Optional(Type.Union([Type.Literal('up'), Type.Literal('down')])),
}, { additionalProperties: false });
type Args = Static<typeof schema>;

// One visible Chrome per shared FC desktop. Never attach to an arbitrary port supplied by the model.
let chrome: Promise<string> | undefined;
let profile: string | undefined;
async function launch() {
  profile ??= await mkdtemp(join(tmpdir(), 'thyme-chrome-'));
  const proc = spawn('google-chrome', ['--user-data-dir=' + profile, '--remote-debugging-port=0',
    '--remote-debugging-address=127.0.0.1', '--no-first-run', '--no-default-browser-check',
    '--start-maximized', 'about:blank'], {
    detached: true, stdio: 'ignore', env: { DISPLAY: ':0', HOME: process.env.HOME, PATH: '/usr/local/bin:/usr/bin:/bin', LANG: 'C.UTF-8' },
  });
  let ended = false;
  proc.once('error', () => { ended = true; });
  proc.once('exit', () => { ended = true; chrome = undefined; });
  proc.unref();
  for (let i = 0; i < 80 && !ended; i++) {
    await wait(100);
    const port = (await readFile(join(profile, 'DevToolsActivePort'), 'utf8').catch(() => '')).split('\n')[0];
    if (!/^\d+$/.test(port)) continue;
    const base = 'http://127.0.0.1:' + port;
    if ((await list(base).catch(() => [])).length) return base;
  }
  if (!ended) proc.kill();
  throw new Error('云电脑 Chrome 未能启动');
}
function endpoint() {
  return chrome ??= launch().catch(error => { chrome = undefined; throw error; });
}
async function list(base: string) {
  const response = await fetch(base + '/json/list', { signal: AbortSignal.timeout(2000) });
  return (await response.json() as Tab[]).filter(t => t.type === 'page' && /^[a-fA-F0-9]{32}$/.test(t.id));
}
const safeURL = (url: string) => {
  const u = checkURL(url, true);
  if (u.protocol !== 'https:') throw new Error('浏览器只允许 HTTPS 地址');
  return u.href;
};
const output = (text: string) => ({ content: [{ type: 'text' as const, text }], details: {} });

export class Browser {
  private selected?: string;
  constructor(private base = endpoint) {}
  async act(args: Args, signal?: AbortSignal, approvals?: Approvals, vision = true) {
    const action = args.action;
    if (action === 'open') args.url = safeURL(args.url ?? '');
    if (['click','fill'].includes(action) && !args.ref) throw new Error('需要页面元素编号');
    if (action === 'fill' && args.text === undefined) throw new Error('缺少输入文字');
    if (action === 'press' && !['Enter','Tab','Escape','ArrowDown','ArrowUp'].includes(args.text ?? '')) throw new Error('按键不支持');
    if (action === 'screenshot' && !vision) throw new Error('当前模型不能读取截图，请使用 observe');
    if (action === 'open') await approvals?.request('browser.open', args, false, signal);
    signal?.throwIfAborted();
    const base = await this.base();
    const tabs = await list(base);
    if (action === 'tabs') return output(JSON.stringify(tabs.map(({id,title,url})=>({id,title,url}))).slice(0,8000));
    if (action === 'select' && !args.tab) throw new Error('缺少标签页 ID');
    const target = action === 'select' ? args.tab : this.selected;
    const tab = target ? tabs.find(t => t.id === target) : tabs[0];
    if (!tab) { this.selected = undefined; throw new Error('标签页已关闭，请重新查看 tabs'); }
    if (action !== 'open' && tab.url !== 'about:blank') safeURL(tab.url);
    if (!['open','observe','screenshot'].includes(action))
      await approvals?.request('browser.' + action, { ...args, page: tab.title, origin: new URL(tab.url).origin }, false, signal);
    signal?.throwIfAborted();
    const bridge = new CDPBridge();
    const abort = () => { void bridge.close(); };
    signal?.addEventListener('abort', abort, { once: true });
    try {
      const page = await bridge.connect({ cdpEndpoint: base.replace('http:', 'ws:') + '/devtools/page/' + tab.id });
      signal?.throwIfAborted();
      if (action !== 'open' && await page.evaluate<string>('location.href') !== tab.url) throw new Error('页面已变化，请重新观察');
      this.selected = tab.id;
      switch (action) {
        case 'open': await bridge.send('Page.bringToFront'); await page.goto(args.url!); break;
        case 'select': await bridge.send('Page.bringToFront'); break;
        case 'close': await bridge.send('Page.close'); this.selected = undefined; return output('已请求关闭标签页');
        case 'click': await page.click(String(args.ref)); break;
        case 'fill': await page.fillText(String(args.ref), args.text!); break;
        case 'press': await page.pressKey(args.text!); break;
        case 'scroll': await page.scroll(args.direction ?? 'down', 480); break;
        case 'screenshot': return { content: [{ type: 'image' as const, mimeType: 'image/png', data: await page.screenshot() }], details: {} };
        case 'observe': break;
        default: throw new Error('浏览器操作无效');
      }
      if (action !== 'observe') await wait(250, undefined, { signal });
      const url = await page.evaluate<string>('location.href');
      if (url !== 'about:blank') safeURL(url ?? '');
      const headings = await page.evaluate<string[]>(`Array.from(document.querySelectorAll('h1,[role="heading"][aria-level="1"]')).slice(0,5).map(e=>e.innerText.slice(0,200))`);
      return output('H1: ' + JSON.stringify(headings) + '\n' + String(await page.snapshot()).slice(0, 16000));
    } finally {
      signal?.removeEventListener('abort', abort);
      await bridge.close();
    }
  }
  tool(approvals: Approvals, vision: boolean): ToolDefinition {
    return { name: 'browser', label: '浏览器', parameters: schema,
      description: 'Operate visible Chrome. open(url) navigates to HTTPS. observe returns numbered elements. click(ref), fill(ref,text), press(text), scroll(direction), tabs, select(tab), close, screenshot. Re-observe after changes. Do not enter secrets.',
      execute: (_id, args, signal) => this.act(args as Args, signal, approvals, vision) };
  }
}
