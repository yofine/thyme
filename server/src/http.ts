import { sharedAction, sharedFrame } from './desktop.js';
import { SharedDesktop } from './shared-desktop.js';
import { duplex } from './duplex.js';
import { createServer, type IncomingMessage, type ServerResponse } from 'node:http';
import { createHash, timingSafeEqual } from 'node:crypto';
import { isDeepStrictEqual } from 'node:util';
import { saveProfile, resolveProfile } from './profile.js';
import { mkdir } from 'node:fs/promises';
import { RuntimeSession } from './runtime.js';
import { parseImages } from './attachments.js';
import { probeMCP } from './connectors.js';
import { HttpError, parseConfig, parseConnector } from './contracts.js';
async function body(request: IncomingMessage, limit = 96_000): Promise<Record<string, unknown>> {
  const chunks: Buffer[] = []; let size = 0;
  for await (const chunk of request) { const bytes = Buffer.from(chunk); size += bytes.length; if (size > limit) throw new HttpError(413, '请求过大'); chunks.push(bytes); }
  const data = Buffer.concat(chunks).toString('utf8');
  try { const parsed = JSON.parse(data || '{}'); if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw 0; return parsed; }
  catch { throw new HttpError(400, 'JSON 格式无效'); }
}
function json(response: ServerResponse, status: number, value: unknown) { response.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' }); response.end(JSON.stringify(value)); }
export async function makeServer(token: string, dir: string) {
  if (token.length < 32) throw new Error('STARLIGHT_TOKEN 必须至少 32 个字符');
  await mkdir(dir, { recursive: true, mode: 0o700 });
  const sessions = new Map<string, RuntimeSession>(); const creating = new Set<string>();
  const occupied = (s: RuntimeSession) => process.env.THYME_DESKTOP === 'shared' &&
    [...sessions.values()].some(other => other !== s && other.desktop?.manualActive);
  const digest = createHash('sha256').update(token).digest();
  const authorized = (header = '') => timingSafeEqual(digest, createHash('sha256').update(header.replace(/^Bearer /, '')).digest());
  const server = createServer(async (request, response) => {
    response.setHeader('X-Content-Type-Options', 'nosniff');
    response.setHeader('Referrer-Policy', 'no-referrer');
    try {
      const url = new URL(request.url ?? '/', 'http://localhost');
      if (url.pathname === '/v1/health' && request.method === 'GET') return json(response, 200, { name: 'thyme Runtime', version: '0.1.0', agent: 'Pi Durable', deployment: process.env.RUNTIME_LOCATION ?? 'local-debug' });
      if (!authorized(request.headers.authorization)) throw new HttpError(401, 'Runtime Token 无效');
      // The FC display belongs to the sandbox. Viewing or touching it needs no Pi session.
      if (process.env.THYME_DESKTOP === 'shared') {
        if (url.pathname === '/v1/desktop/frame' && request.method === 'GET')
          return json(response, 200, await sharedFrame());
        if (url.pathname === '/v1/desktop/action' && request.method === 'POST')
          return json(response, 200, await sharedAction(await body(request)));
      }
      // Read the existing display without creating a Pi session or taking the input lock.
      if (url.pathname === '/v1/desktop/preview' && request.method === 'GET' && process.env.THYME_DESKTOP === 'shared') {
        const image = await new SharedDesktop().screenshot();
        response.writeHead(200, { 'Content-Type': 'image/png', 'Cache-Control': 'no-store' });
        return response.end(image);
      }
      if (url.pathname === '/v1/connection' && request.method === 'GET') return json(response, 200, { profile: '1', deployment: process.env.RUNTIME_LOCATION ?? 'local-debug' });
      if (url.pathname === '/v1/profile' && request.method === 'PUT') {
        const profileID = await saveProfile(dir, await body(request));
        return json(response, 200, { profileID, deployment: process.env.RUNTIME_LOCATION ?? 'local-debug' });
      }
      if (url.pathname === '/v1/connectors/probe' && request.method === 'POST') {
        const connector = parseConnector((await body(request)).connector);
        try { return json(response, 200, await probeMCP(connector)); }
        catch { throw new HttpError(400, 'MCP 连接失败，请检查账号授权、接入地址与凭证；未保存连接。'); }
      }
      if (url.pathname === '/v1/sessions' && request.method === 'POST') {
        const input = await body(request, 12_000_000); const config = input.profileID === undefined
          ? parseConfig(input.config) : await resolveProfile(dir, input.profileID, input.credentials);
        const id = typeof input.id === 'string' && input.id ? input.id : undefined;
        if (id && sessions.has(id)) {
          const s = sessions.get(id)!;
          if (!isDeepStrictEqual(config, s.config)) throw new HttpError(409, '配置已更改，请使用新的会话 ID');
          s.lastUsed = Date.now(); return json(response, 200, s.snapshot());
        }
        if (sessions.size + creating.size >= 8) {
          const idle = [...sessions.values()].filter(x => !x.busy && !x.background && !x.desktop?.manualActive)
            .sort((a,b) => a.lastUsed - b.lastUsed)[0];
          if (idle) { sessions.delete(idle.id); await idle.close(); }
        }
        if (sessions.size + creating.size >= 8) throw new HttpError(429, '活跃对话过多，请关闭部分对话');
        const key = id ?? crypto.randomUUID(); if (creating.has(key)) throw new HttpError(409, '会话正在连接'); creating.add(key);
        try { const s = await RuntimeSession.create(config, dir, id, input.history); sessions.set(s.id, s); return json(response, 201, s.snapshot()); }
        finally { creating.delete(key); }
      }
      const match = /^\/v1\/sessions\/([a-f0-9-]{36})(?:\/(.*))?$/.exec(url.pathname);
      const s = match ? sessions.get(match[1]) : undefined;
      if (!match || !s) throw new HttpError(404, '会话已过期，请重新连接'); s.lastUsed = Date.now();
      const action = match[2];
      if (!action && request.method === 'DELETE') { await s.close(); sessions.delete(s.id); return json(response, 200, { closed: true }); }
      if (action?.startsWith('decks/') && request.method === 'GET') {
        const data = await s.deck(action.slice('decks/'.length));
        response.writeHead(200, { 'Content-Type': 'application/octet-stream', 'Cache-Control': 'no-store' });
        return response.end(data);
      }
      if (action === 'prompt' && request.method === 'POST') {
        const input = await body(request, 12_000_000); if (typeof input.text !== 'string' || !input.text.trim() || input.text.length > 24_000) throw new HttpError(400, '请输入 1–24000 字符的任务');
        if (s.desktop?.manualActive || occupied(s)) throw new HttpError(409, '请先结束手动电脑会话，再交给 Agent 执行');
        if (input.requestId !== undefined && (typeof input.requestId !== 'string' || !/^[a-zA-Z0-9_-]{1,128}$/.test(input.requestId))) throw new HttpError(400, 'requestId 无效');
        const fresh = await s.prompt(input.text.trim(), parseImages(input.images, s.config.provider.vision), input.requestId, false, input.memories);
        return fresh ? json(response, 202, { accepted: true }) : json(response, 200, { accepted: true, duplicate: true, ...s.snapshot() });
      }
      if (action === 'stop' && request.method === 'POST') { await s.stop(); return json(response, 200, { stopped: true }); }
      if (action === 'events' && request.method === 'GET') {
        const after = Number(url.searchParams.get('after') ?? 0); if (!Number.isSafeInteger(after) || after < 0) throw new HttpError(400, '事件游标无效');
        if (s.events[0] && after < s.events[0].id - 1) throw new HttpError(409, '事件已过期，请重新连接会话');
        response.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache, no-transform', 'X-Accel-Buffering': 'no' }); response.write(': connected\n\n');
        const unsubscribe = s.subscribe(after, event => { if (!response.destroyed && !response.write(`id: ${event.id}\ndata: ${JSON.stringify(event)}\n\n`)) { if (response.writableLength > 8_000_000) response.destroy(); } });
        const heartbeat = setInterval(() => { response.write(': heartbeat\n\n'); s.lastUsed = Date.now(); }, 15_000);
        response.on('close', () => { clearInterval(heartbeat); unsubscribe(); }); return;
      }
      if (action?.startsWith('approvals/') && request.method === 'POST') {
        const approvalID = action.slice('approvals/'.length); const pending = s.approvals.get(approvalID); if (!pending) throw new HttpError(409, '确认已过期，未执行操作');
        const input = await body(request); if (typeof input.allowed !== 'boolean') throw new HttpError(400, '缺少确认结果');
        s.approvals.answer(approvalID, input.allowed, input.result); return json(response, 200, { accepted: true });
      }
      if (action?.startsWith('desktop/')) {
        if (!s.desktop) throw new HttpError(400, '请配置云电脑沙箱');
        if (s.busy || s.background || (action === 'desktop/open' && occupied(s))) throw new HttpError(409, 'Agent 正在操作，请先停止任务后接管');
        const supported = (request.method === 'POST' && ['desktop/open', 'desktop/action'].includes(action)) ||
          (request.method === 'GET' && action === 'desktop/frame') || (request.method === 'DELETE' && action === 'desktop/close');
        if (!supported) throw new HttpError(404, '电脑接口不存在');
        s.busy = true;
        try {
          if (action === 'desktop/close') { await s.desktop.release(); return json(response, 200, { released: true }); }
          if (action === 'desktop/open') return json(response, 200, await s.desktop.openManual());
          if (action === 'desktop/frame') return json(response, 200, await s.desktop.manualFrame());
          return json(response, 200, await s.desktop.manualAction(await body(request)));
        } finally { s.busy = false; }
      }
      if (action === 'screenshot' && request.method === 'GET') {
        if (!s.desktop) throw new HttpError(400, '请配置云电脑沙箱');
        if (s.busy || s.background) throw new HttpError(409, '任务执行中，请查看 Agent 返回的截图');
        s.busy = true;
        let image: Buffer;
        try { image = await s.desktop.screenshot(); }
        finally { try { await s.desktop.release(); } finally { s.busy = false; } }
        // Only report success once cost-bearing resources have been released.
        response.writeHead(200, { 'Content-Type': 'image/png', 'Cache-Control': 'no-store' }); response.end(image);
        return;
      }
      throw new HttpError(404, '接口不存在');
    } catch (error) {
      if (response.headersSent) { response.end(); return; }
      const status = error instanceof HttpError ? error.status : 500;
      json(response, status, { error: error instanceof HttpError ? error.message : 'Runtime 执行失败，请检查配置或重新连接' });
    }
  });
  const closeSockets = duplex(server, sessions, authorized, occupied);
  server.requestTimeout = 30_000;
  const cleanup = setInterval(() => { for (const [id, s] of sessions) if (!s.busy && !s.background && Date.now() - s.lastUsed > 30 * 60_000) { sessions.delete(id); void s.close(); } }, 60_000);
  const dispose = async () => { clearInterval(cleanup); closeSockets(); await Promise.allSettled([...sessions.values()].map(s => s.close())); sessions.clear(); server.closeAllConnections(); await new Promise<void>(resolve => server.close(() => resolve())); };
  return { server, sessions, dispose };
}
