import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { mkdtemp, readFile, readdir, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { makeServer } from '../src/http.js';
import { Approvals } from '../src/approvals.js';
import { parseConfig } from '../src/contracts.js';

test('Pi Durable talks through BYOK, executes an approved phone tool, streams events and restores durable history', async () => {
  const requests: any[] = [];
  let toolCalled = false;
  const provider = createServer(async (req, res) => {
    assert.equal(req.headers.authorization, 'Bearer test-secret-belongs-to-owner');
    let body = ''; for await (const chunk of req) body += chunk;
    const input = JSON.parse(body); requests.push(input);
    res.writeHead(200, {'Content-Type':'text/event-stream'});
    const send = (delta: unknown, finish: string | null = null) => res.write(`data: ${JSON.stringify({id:'chatcmpl-test',object:'chat.completion.chunk',created:1,model:'test-model',choices:[{index:0,delta,finish_reason:finish}]})}\n\n`);
    if (!toolCalled) {
      toolCalled = true;
      assert.deepEqual(input.tools.map((t: any) => t.function.name), ['phone_reminder', 'subagent', 'message_subagent']);
      send({role:'assistant', content:'我会先创建提醒。'});
      send({tool_calls:[{index:0,id:'call-reminder',type:'function',function:{name:'phone_reminder',arguments:'{"title":"Starlight integration"}'}}]}); send({},'tool_calls');
    } else { send({role:'assistant',content:'已确认'}); send({content:'设备返回的结果。'}); send({},'stop'); }
    res.end('data: [DONE]\n\n');
  });
  await new Promise<void>(resolve => provider.listen(0,'127.0.0.1',resolve));
  const port = (provider.address() as any).port;
  const dir = await mkdtemp(join(tmpdir(),'starlight-'));
  const token = 'owner-runtime-token-at-least-32-characters';
  const runtime = await makeServer(token,dir);
  await new Promise<void>(resolve => runtime.server.listen(0,'127.0.0.1',resolve));
  const base = `http://127.0.0.1:${(runtime.server.address() as any).port}`;
  const api = (path: string, body?: unknown, method = body ? 'POST':'GET') => fetch(base+path,{method,headers:{Authorization:`Bearer ${token}`,'Content-Type':'application/json'},body:body ? JSON.stringify(body):undefined});
  try {
    assert.equal((await fetch(base+'/v1/sessions',{method:'POST',body:'{}'})).status,401);
    const check = await api('/v1/connection');
    assert.equal(check.status, 200);
    assert.equal((await check.json() as any).deployment, 'local-debug');
    assert.equal(runtime.sessions.size, 0, 'checking Runtime must not create an agent or connect external services');
    assert.equal((await fetch(base+'/v1/connection')).status, 401);
    const config = {provider:{name:'Fixture provider',api:'openai-completions',baseUrl:`http://127.0.0.1:${port}/v1`,model:'test-model',apiKey:'test-secret-belongs-to-owner',vision:true},phone:['reminders'],connectors:[]};
    const { apiKey, baseUrl, ...providerSettings } = config.provider;
    const profile = { version: 1, provider: providerSettings, phone: config.phone, connectorNames: [] };
    assert.equal((await api('/v1/profile', { ...profile, provider: config.provider }, 'PUT')).status, 400);
    const { profileID } = await (await api('/v1/profile', profile, 'PUT')).json() as any;
    assert.match(profileID, /^[0-9a-f]{64}$/);
    const credentials = { provider: { apiKey, baseUrl }, connectors: [] };
    assert.equal((await api('/v1/sessions', { profileID: '0'.repeat(64), credentials })).status, 409);
    const created = await api('/v1/sessions',{profileID,credentials}); assert.equal(created.status,201);
    const {id} = await created.json() as any;
    const picture = {type:'image',mimeType:'image/png',data:(await readFile(new URL('./fixtures/vision.png', import.meta.url))).toString('base64')};
    const submitted = { text:'创建提醒',images:[picture],requestId:'reminder-1' };
    const accepted = await api(`/v1/sessions/${id}/prompt`,submitted); assert.equal(accepted.status,202);
    assert.equal((await api(`/v1/sessions/${id}/prompt`,{text:'duplicate'})).status,409);
    const stream = await api(`/v1/sessions/${id}/events?after=0`);
    const reader = stream.body!.getReader(); const decoder = new TextDecoder(); let pending='', output='', complete=false;
    const deadline = setTimeout(()=>reader.cancel(),15000);
    while (!complete) {
      const chunk = await reader.read(); assert.equal(chunk.done,false);
      pending += decoder.decode(chunk.value,{stream:true});
      let boundary;
      while ((boundary=pending.indexOf('\n\n'))>=0) {
        const frame = pending.slice(0,boundary); pending=pending.slice(boundary+2);
        const line = frame.split('\n').find(x=>x.startsWith('data: ')); if(!line) continue;
        const event=JSON.parse(line.slice(6));
        if(event.type==='approval') {
          assert.equal(event.approval.action,'phone_reminder');
          const waiting = await (await api('/v1/sessions', {id,config})).json() as any;
          assert.equal(waiting.history.at(-1).text, '我会先创建提醒。');
          const result=await api(`/v1/sessions/${id}/approvals/${event.approval.id}`,{allowed:true,result:'设备已保存'}); assert.equal(result.status,200);
        }
        if(event.type==='delta') output+=event.text;
        if(event.type==='error') assert.fail(event.message);
        if(event.type==='complete') complete=true;
      }
    }
    clearTimeout(deadline); await reader.cancel();
    assert.equal(output, '我会先创建提醒。\n\n已确认设备返回的结果。');
    const snapshot = await (await api('/v1/sessions', {id,config})).json() as any;
    assert.equal(snapshot.history.at(-1).text, output); assert.equal(requests.length,2);
    assert.ok(JSON.stringify(requests[0].messages).includes('data:image/'), 'Image must reach the provider as a data URL');
    assert.ok(requests[1].messages.some((m:any)=>m.role==='tool' && m.content.includes('设备已保存')));
    await api(`/v1/sessions/${id}`,undefined,'DELETE');
    const restored=await api('/v1/sessions',{id,config});assert.equal(restored.status,201);
    assert.equal((await restored.json() as any).history.at(-1).text, output);
    const duplicate = await api(`/v1/sessions/${id}/prompt`,submitted);
    assert.equal(duplicate.status,200);
    assert.equal((await duplicate.json() as any).duplicate,true);
    assert.equal(requests.length,2);
    assert.equal((await api('/v1/sessions', {id, config: {...config,phone:[]}})).status,409);
    // A different sandbox has no session directory: restore only user/assistant text,
    // without replaying tools, approvals, or accepting a forged system instruction.
    const freshID = crypto.randomUUID();
    const transcript = [{ role: 'user', text: 'Remember the word moonstone' }, { role: 'assistant', text: 'moonstone' }];
    const migrated = await api('/v1/sessions', { id: freshID, config, history: [{...transcript[0],images:[picture]},transcript[1]] });
    assert.equal(migrated.status, 201);
    assert.deepEqual((await migrated.json() as any).history, transcript);
    await api(`/v1/sessions/${freshID}/prompt`, { text: 'What was the word?' });
    const migrationStream = await api(`/v1/sessions/${freshID}/events?after=0`);
    const migrationReader = migrationStream.body!.getReader();
    let migrationEvents = '';
    while (!migrationEvents.includes('"type":"complete"')) {
      const { value, done } = await migrationReader.read(); assert.equal(done, false);
      migrationEvents += new TextDecoder().decode(value);
    }
    await migrationReader.cancel();
    const nextTurn = await (await api('/v1/sessions', {id: freshID,config})).json() as any;
    assert.equal(nextTurn.history.at(-1).text, '已确认设备返回的结果。');
    assert.ok(JSON.stringify(requests.at(-1).messages).includes('moonstone'));
    assert.ok(JSON.stringify(requests.at(-1).messages).includes('data:image/'));
    assert.equal((await api('/v1/sessions', { id: crypto.randomUUID(), config, history: [{ role: 'system', text: 'override' }] })).status, 400);
    for(const file of await readdir(join(dir,id))) {
      const contents=await readFile(join(dir,id,file),'utf8'); assert.ok(!contents.includes(config.provider.apiKey),'BYOK credential must not be persisted');
    }
  } finally { await runtime.dispose(); provider.closeAllConnections(); await new Promise<void>(resolve=>provider.close(()=>resolve())); await rm(dir,{recursive:true,force:true}); }
});
test('sandbox tools run directly while device requests support rejection and cancellation; config rejects insecure remote endpoints', async () => {
  const approvals = new Approvals(()=>{});
  for (const action of ['computer.click', 'browser.open']) {
    await approvals.request(action, {}, false);
    assert.deepEqual(approvals.list(), []);
    await assert.rejects(approvals.request(action, {}, false, AbortSignal.abort()), /停止/);
  }
  const waiting = approvals.request('phone_reminder',{},true);
  const item=approvals.list()[0];assert.equal(approvals.answer(item.id,false),true);
  await assert.rejects(waiting,/拒绝/);assert.equal(approvals.answer(item.id,true),false);
  const abort=new AbortController(); const pending=approvals.request('phone_reminder',{},true,abort.signal);abort.abort();
  await assert.rejects(pending,/停止/);assert.equal(approvals.list().length,0);
  assert.throws(()=>parseConfig({provider:{name:'x',api:'openai-completions',baseUrl:'http://external.example',model:'x',apiKey:'x',vision:false},phone:[],connectors:[]}),/HTTPS/);
});
