import { WebSocketServer, WebSocket } from 'ws';
import type { Server } from 'node:http';
import { HttpError, redact } from './contracts.js';
import type { RuntimeSession } from './runtime.js';
import { parseImages } from './attachments.js';

export function duplex(server: Server, sessions: Map<string, RuntimeSession>, authorized: (header?: string) => boolean,
  occupied: (session: RuntimeSession) => boolean) {
  const wss = new WebSocketServer({ noServer: true, maxPayload: 12_000_000, perMessageDeflate: false });
  server.on('upgrade', (req, socket, head) => {
    const reject = (status: number) => socket.end('HTTP/1.1 ' + status + ' Rejected\r\nConnection: close\r\n\r\n');
    if (!authorized(req.headers.authorization)) return reject(401);
    const match = /^\/v1\/sessions\/([a-f0-9-]{36})\/live\?after=(\d+)$/.exec(req.url ?? '');
    const session = match && sessions.get(match[1]);
    if (!session || session.closed) return reject(404);
    const cursor = Number(match[2]);
    if (!Number.isSafeInteger(cursor) || cursor > session.lastEventID || cursor < (session.events[0]?.id ?? 1) - 1)
      return reject(409);
    wss.handleUpgrade(req, socket, head, ws => {
      const send = (value: unknown) => {
        if (ws.bufferedAmount > 12_000_000) return ws.terminate();
        if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(value));
      };
      const detach = session.subscribe(cursor, send);
      const heartbeat = setInterval(() => {
        if (session.closed) ws.close(1000);
        else if (ws.readyState === WebSocket.OPEN) ws.ping();
      }, 15_000);
      ws.on('error', () => ws.terminate());
      ws.on('close', () => { detach(); clearInterval(heartbeat); });
      // Serialize admission, never generation. Stop and approvals use the same session over HTTP.
      let line = Promise.resolve();
      ws.on('message', (bytes, binary) => {
        line = line.then(async () => {
          let requestId: string | undefined;
          try {
            if (binary) throw new HttpError(400, '仅支持文本帧');
            const input = JSON.parse(bytes.toString());
            if (input.type !== 'prompt' || typeof input.requestId !== 'string' || !/^[a-zA-Z0-9_-]{1,128}$/.test(input.requestId))
              throw new HttpError(400, '消息格式错误');
            requestId = input.requestId;
            if (typeof input.text !== 'string' || !input.text.trim() || input.text.length > 24_000)
              throw new HttpError(400, '请输入 1–24000 字符的任务');
            if (session.desktop?.manualActive || occupied(session)) throw new HttpError(409, '请先结束手动操作');
            const fresh = await session.prompt(input.text.trim(), parseImages(input.images, session.config.provider.vision), requestId, true);
            send({ type: 'accepted', requestId, duplicate: !fresh });
          } catch (e) {
            send({ type: 'rejected', requestId, message: redact(e, session.config) });
          }
        });
      });
      send({ type: 'ready' });
    });
  });
  return () => { for (const client of wss.clients) client.terminate(); wss.close(); };
}
