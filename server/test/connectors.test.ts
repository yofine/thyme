import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { mkdtemp, rm, readFile, readdir } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { connectMCP } from '../src/connectors.js';
import { Approvals } from '../src/approvals.js';
import { makeServer } from '../src/http.js';
import { parseConnector, redact } from '../src/contracts.js';

test('authenticated MCP probe paginates; approved tool reaches remote transport', async () => {
  let mutations = 0;
  const remote = createServer(async (req, res) => {
    if (req.method !== 'POST') { res.writeHead(405); res.end(); return; }
    assert.equal(req.headers.authorization, 'Bearer fixture-account-token');
    assert.equal(new URL(req.url!, 'http://localhost').searchParams.get('key'), 'fixture-url-key');
    let body = ''; for await (const c of req) body += c;
    const input = JSON.parse(body);
    if (input.id === undefined) { res.writeHead(202); res.end(); return; }
    let result: unknown;
    if (input.method === 'initialize') result = { protocolVersion: '2025-03-26', capabilities: { tools: {} }, serverInfo: { name: 'Explicit MCP fixture', version: '1' } };
    else if (input.method === 'tools/list') result = input.params?.cursor ? { tools: [{ name: 'create_item', description: 'Create a fixture item', inputSchema: { type: 'object', properties: { title: { type: 'string' } }, required: ['title'] } }] } : { tools: [{ name: 'list_items', description: 'List fixture items', inputSchema: { type: 'object', properties: {} } }], nextCursor: 'page2' };
    else if (input.method === 'tools/call') { mutations++; result = { content: [{ type: 'text', text: `remote committed ${input.params.arguments.title}` }] }; }
    else { res.writeHead(405); res.end(); return; }
    res.writeHead(200, { 'Content-Type': 'application/json' }); res.end(JSON.stringify({ jsonrpc: '2.0', id: input.id, result }));
  });
  await new Promise<void>(resolve => remote.listen(0, '127.0.0.1', resolve));
  const url = `http://127.0.0.1:${(remote.address() as any).port}/mcp?key=fixture-url-key`;
  const connector = parseConnector({ name: 'Fixture', url, token: 'fixture-account-token' });
  const dir = await mkdtemp(join(tmpdir(), 'aha-mcp-'));
  const token = 'fixture-owner-runtime-token-long-enough';
  const runtime = await makeServer(token, dir);
  await new Promise<void>(resolve => runtime.server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${(runtime.server.address() as any).port}`;
  let connection: Awaited<ReturnType<typeof connectMCP>> | undefined;
  try {
    const request = (auth: string) => fetch(base + '/v1/connectors/probe', { method: 'POST', headers: { Authorization: `Bearer ${auth}`, 'Content-Type': 'application/json' }, body: JSON.stringify({ connector }) });
    assert.equal((await request('wrong-runtime-token')).status, 401);
    const response = await request(token); assert.equal(response.status, 200);
    const catalog = await response.json() as any;
    assert.equal(catalog.tools.length, 2); assert.match(catalog.tools[1].name, /create_item/); assert.equal(mutations, 0);
    const send = (path: string, method: string, body: unknown) => fetch(base + path, { method,
      headers: {Authorization: 'Bearer ' + token, 'Content-Type':'application/json'}, body:JSON.stringify(body) });
    const profile = { version:1, provider:{name:'Test', api:'openai-completions', model:'test', vision:false}, phone:[], connectorNames:['Fixture'] };
    const { profileID } = await (await send('/v1/profile','PUT',profile)).json() as any;
    const credentials = { provider:{ apiKey:'test-byok-token', baseUrl:'https://example.invalid' }, connectors:[{ url,token:connector.token }] };
    const reply = await send('/v1/sessions','POST',{profileID,credentials});
    assert.equal(reply.status,201);
    const { id } = await reply.json() as any;
    assert.deepEqual(runtime.sessions.get(id)?.config.connectors,[connector]);
    assert.equal(mutations,0);
    for (const folder of ['profiles',id]) {
      for(const file of await readdir(join(dir,folder))) {
        const contents = await readFile(join(dir,folder,file),'utf8');
        assert.doesNotMatch(contents,/fixture-url-key|fixture-account-token|test-byok-token/);
      }
    }
    let approval: any;
    const approvals = new Approvals((_type, data) => { if (data.approval) approval = data.approval; });
    connection = await connectMCP([connector], approvals);
    const pending = connection.tools[1].execute('call', { title: 'approved' }, undefined, undefined, {} as any);
    assert.equal(mutations, 0); assert.equal(approval.action, 'Fixture.create_item');
    approvals.answer(approval.id, true, 'approved');
    const result = await pending; assert.equal(mutations, 1); assert.match(JSON.stringify(result), /remote committed approved/);
    const secretConfig = { provider: { apiKey: 'provider' }, connectors: [connector] } as any;
    const error = redact(new Error(`failed ${url} fixture-url-key Bearer fixture-account-token`), secretConfig);
    assert.ok(!error.includes('fixture-url-key')); assert.ok(!error.includes('fixture-account-token'));
  } finally {
    await connection?.close(); await runtime.dispose(); remote.closeAllConnections(); await new Promise<void>(resolve => remote.close(() => resolve())); await rm(dir, { recursive: true, force: true });
  }
});

test('desktop screenshot is not delivered as success if release fails', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'aha-release-'));
  const token = 'fixture-owner-runtime-token-long-enough';
  const runtime = await makeServer(token, dir);
  await new Promise<void>(resolve => runtime.server.listen(0, '127.0.0.1', resolve));
  const id = '00000000-0000-4000-8000-000000000001';
  const session = { busy: false, lastUsed: Date.now(), close: async () => {}, desktop: { screenshot: async () => Buffer.from('explicit fixture'), release: async () => { throw new Error('explicit release failure'); } } };
  runtime.sessions.set(id, session as any);
  try {
    const response = await fetch(`http://127.0.0.1:${(runtime.server.address() as any).port}/v1/sessions/${id}/screenshot`, { headers: { Authorization: `Bearer ${token}` } });
    assert.equal(response.status, 500);
    assert.ok(response.headers.get('content-type')?.includes('application/json'));
    assert.equal(session.busy, false);
  } finally { await runtime.dispose(); await rm(dir, { recursive: true, force: true }); }
});
