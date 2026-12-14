import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { setTimeout as wait } from 'node:timers/promises';
import { Browser } from './browser.js';

const execute = promisify(execFile);
const env = { DISPLAY: ':0', HOME: process.env.HOME, PATH: '/usr/local/bin:/usr/bin:/bin', LANG: 'C.UTF-8' };
const run = (command: string, ...args: string[]) => execute(command, args, { env, timeout: 10000 });
const mouse = (...args: string[]) => run('xdotool', ...args);

// The phone owns the FC lease. Session close only relinquishes desktop control.
export class SharedDesktop {
  readonly wait = wait;
  async screenshot() {
    const dir = await mkdtemp(join(tmpdir(), 'thyme-frame-'));
    try {
      const path = join(dir, 'screen.png');
      await run('scrot', '--pointer', path);
      return await readFile(path);
    } finally { await rm(dir, { recursive: true, force: true }); }
  }
  async moveMouse(x: number, y: number) {
    if (!Number.isInteger(x) || !Number.isInteger(y) || x < 0 || y < 0 || x >= 1280 || y >= 800)
      throw new Error('点击坐标超出桌面');
    await mouse('mousemove', String(x), String(y));
  }
  async leftClick(x?: number, y?: number) {
    if (x !== undefined && y !== undefined) await this.moveMouse(x,y);
    await mouse('click','1');
  }
  async doubleClick(x: number, y: number) {
    await this.moveMouse(x,y);
    await mouse('click','--repeat','2','1');
  }
  async rightClick(x: number, y: number) {
    await this.moveMouse(x,y);
    await mouse('click','3');
  }
  async write(text: string) { await mouse('type','--delay','1','--',text); }
  async press(key: string) { await mouse('key','--clearmodifiers',key); }
  async scroll(direction: 'up'|'down', amount: number) {
    if (!Number.isInteger(amount) || amount < 1 || amount > 20) throw new Error('滚动距离无效');
    await mouse('click','--repeat',String(amount),direction === 'up' ? '4' : '5');
  }
  async openURL(url: string) {
    await new Browser().act({ action: 'open', url });
  }
}
