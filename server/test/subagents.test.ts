import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { once } from 'node:events';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { WebSocket } from 'ws';
import { makeServer } from '../src/http.js';

test('duplex Pi: launch, interleave chat, child question, parent reply, hidden result, reconnect', { timeout: 15000 }, async t => {
  const trace: string[] = [];
  const previous = process.env.THYME_DESKTOP;
  process.env.THYME_DESKTOP = 'shared';
  let job = 0, desktopJob = 0;
  let finishSlides!: () => void;
  const slidesReady = new Promise<void>(resolve => { finishSlides = resolve; });
  let resume!: () => void;
  const gate = new Promise<void>(resolve => { resume = resolve; });
  const provider = createServer(async (req, res) => {
    let body = ''; for await (const chunk of req) body += chunk;
    const input = JSON.parse(body);
    const names = input.tools.map((t: any) => t.function.name);
    const child = names.includes('message_parent');
    assert.equal(input.enable_thinking, true);
    const system = input.messages.filter((m: any) => m.role === 'system').map((m: any) => m.content).join('\n');
    assert.equal(system.split('亲爱的 thyme，').length - 1, child ? 0 : 1);
    assert.equal(system.includes('愿你拥有许多个春天。'), !child);
    if (!child) assert.deepEqual(names, ['subagent', 'message_subagent']);
    const last = input.messages.filter((m: any) => m.role !== 'system').at(-1);
    const content = Array.isArray(last.content) ? last.content[0].text : last.content;
    trace.push((child ? 'child ' : 'root ') + content);
    res.writeHead(200, {'Content-Type':'text/event-stream'});
    const send = (delta: unknown, finish_reason: string | null = null) => res.write('data: '+JSON.stringify({
      id:'test', object:'chat.completion.chunk', created:1, model:'test', choices:[{ index:0,delta,finish_reason }]
    })+'\n\n');
    const call = (name: string, args: unknown) => {
      send({ role:'assistant', tool_calls:[{index:0,id:'call-'+trace.length,type:'function',function:{name,arguments:JSON.stringify(args)}}] });
      send({}, 'tool_calls');
    };
    const answer = (text: string) => { send({ role:'assistant',content:text }); send({},'stop'); };
    if (names.includes('render_deck')) {
      assert.deepEqual(names, ['render_deck', 'message_parent']);
      assert.match(system, /guizang-ppt-skill/);
      if (last.role === 'tool') answer('完成');
      else if (content.startsWith('做一份失败测试')) answer('假的成功');
      else {
        await slidesReady;
        call('render_deck', {style:'swiss', slides:['春天','夏天','秋天'].map(title => ({
          title, lead:'<script>alert(1)</script> $&', points:[], talk:['</script><script>bad()</script>'], transition:'继续',
        }))});
      }
    } else if (child) {
      assert.deepEqual(names, names.includes('browser') ? ['browser','computer','message_parent'] : ['message_parent']);
      if (content === '云一' || content === '云二') assert.ok(names.includes('browser'));
      if (content === '云一') call('message_parent',{mode:'question',message:'云电脑等待'});
      else if (content === '云二') answer('第二个完成');
      else if (content === '确定') answer('第一个完成');
      else if (content === '长任务') { await gate; call('message_parent',{mode:'progress',message:'已完成第一步'}); }
      else if (content === '改成绿色') answer('已改成绿色');
      else if (content === '取消任务') call('message_parent',{mode:'question',message:'需要更多信息'});
      else if (content === '独立工作') call('message_parent',{mode:'question',message:'请指定颜色'});
      else if (content === '蓝色') answer('已选蓝色');
      else answer('子任务异常');
    } else if (content.includes('附件已生成')) answer('四季演示已完成');
    else if (content.includes('没有生成演示文稿')) answer('未能生成');
    else if (content === '开始') call('subagent',{kind:'general',task:'独立工作'});
    else if (content === '首个') call('subagent',{kind:'cloud_computer',task:'云一'});
    else if (content === '下个') call('subagent',{kind:'cloud_computer',task:'云二'});
    else if (content.startsWith('{') && content.includes('云电脑等待')) answer('等你确认');
    else if (content === '确定') call('message_subagent',{id:desktopJob,action:'send',message:'确定'});
    else if (content === '耗时') call('subagent',{kind:'general',task:'长任务'});
    else if (content === '等待') call('subagent',{kind:'general',task:'取消任务'});
    else if (content === '改需求') call('message_subagent',{id:job,action:'send',message:'改成绿色'});
    else if (content === '取消') call('message_subagent',{id:job,action:'stop'});
    else if (content.includes('已请求停止')) answer('取消好了');
    else if (content.includes('需要更多信息')) answer('请补充');
    else if (content.includes('已改成绿色')) answer('绿色完成');
    else if (content.includes('已派发')) {
      job = Number(content.match(/任务 (\d+)/)?.[1]);
      await new Promise(r => setTimeout(r, 60));
      answer('已开始');
    } else if (content.includes('请指定颜色')) answer('你喜欢什么颜色？');
    else if (content === '选蓝色') call('message_subagent',{id:job,action:'send',message:'蓝色'});
    else if (content.includes('已投递')) answer('收到');
    else if (content.includes('已选蓝色')) answer('处理完了');
    else answer('还在');
    res.end('data: [DONE]\n\n');
  });
  provider.listen(0,'127.0.0.1'); await once(provider,'listening');
  const dir = await mkdtemp(join(tmpdir(),'thyme-sub-'));
  const token = crypto.randomUUID();
  const runtime = await makeServer(token,dir);
  runtime.server.listen(0,'127.0.0.1'); await once(runtime.server,'listening');
  const base = 'http://127.0.0.1:'+(runtime.server.address() as any).port;
  // Keep the provider's real hostname through Pi's request hooks, then serve the stream locally.
  const baseUrl = 'https://token-plan.cn-beijing.maas.aliyuncs.com/compatible-mode/v1';
  const send = globalThis.fetch;
  t.mock.method(globalThis, 'fetch', (url: string | URL | Request, init?: RequestInit) => {
    const target = new URL(url instanceof Request ? url.url : String(url));
    if (target.hostname === '127.0.0.1') return send(url, init);
    assert.equal(target.href, baseUrl + '/chat/completions');
    return send('http://127.0.0.1:' + (provider.address() as any).port, init);
  });
  const config = {provider:{name:'百炼',api:'openai-completions',baseUrl,model:'qwen3.8-flash',apiKey:'test-key',vision:true},phone:[],connectors:[]};
  const headers = {Authorization:'Bearer '+token};
  const connect = async (id?: string) => await (await fetch(base+'/v1/sessions',{method:'POST',headers,body:JSON.stringify({id,config})})).json() as any;
  const { id } = await connect();
  const ws = new WebSocket(base.replace('http','ws')+'/v1/sessions/'+id+'/live?after=0',{headers});
  const events: any[] = [];
  ws.on('message',buf=>events.push(JSON.parse(buf.toString())));
  const wait = async (predicate: () => boolean) => {
    for (let i=0;i<300;i++) { if (predicate()) return; await new Promise(r=>setTimeout(r,10)); }
    assert.fail(JSON.stringify({trace, events}));
  };
  const prompt = (text:string) => ws.send(JSON.stringify({type:'prompt',text,requestId:crypto.randomUUID()}));
  try {
    await wait(()=>events.some(e=>e.type==='ready'));
    prompt('开始');
    await wait(()=>!!job);
    prompt('在吗');
    await wait(()=>events.some(e=>e.text==='你喜欢什么颜色？') && events.some(e=>e.text==='还在'));
    const midway = await connect(id);
    assert.equal(midway.background,1);
    assert.equal(midway.busy,false);
    prompt('选蓝色');
    await wait(()=>events.some(e=>e.text==='处理完了') && events.at(-1)?.type==='complete');
    const result = await connect(id);
    assert.ok(!JSON.stringify(result.history).includes('愿你拥有许多个春天'));
    assert.equal(result.background,0);
    assert.deepEqual(result.history.filter((m:any)=>m.role==='user').map((m:any)=>m.text), ['开始','在吗','选蓝色']);
    assert.deepEqual(result.history.filter((m:any)=>m.role==='assistant').map((m:any)=>m.text).sort(), ['已开始','还在','你喜欢什么颜色？','收到','处理完了'].sort());
    assert.equal(events.filter(e=>e.type==='complete').length,1);
    assert.equal(new Set(events.filter(e=>e.type==='delta').map(e=>e.turn)).size,5);
    events.length=0;
    prompt('耗时');
    await wait(()=>events.some(e=>e.text==='已开始'));
    prompt('改需求');
    await wait(()=>events.some(e=>e.text==='收到'));
    resume();
    await wait(()=>events.at(-1)?.type==='complete');
    assert.deepEqual(events.filter(e=>e.type==='progress').map(e=>e.text),['已完成第一步']);
    assert.deepEqual(events.filter(e=>e.type==='delta').map(e=>e.text),['已开始','收到','绿色完成'],JSON.stringify(trace));
    events.length=0;
    prompt('等待');
    await wait(()=>events.some(e=>e.text==='请补充'));
    prompt('取消');
    await wait(()=>events.at(-1)?.type==='complete');
    assert.equal(events.at(-1)?.cancelled,false);
    assert.equal(events.filter(e=>e.type==='delta').at(-1)?.text,'取消好了');
    assert.equal((await connect(id)).background,0);
    events.length=0;
    prompt('首个');
    await wait(()=>events.some(e=>e.text==='等你确认'));
    desktopJob=job;
    prompt('下个');
    await wait(()=>events.filter(e=>e.text==='已开始').length===2);
    assert.equal((await connect(id)).background,2);
    assert.ok(!trace.includes('child 云二'));
    prompt('确定');
    await wait(()=>events.at(-1)?.type==='complete');
    assert.ok(trace.indexOf('child 云二')>trace.indexOf('child 确定'));
    assert.equal(trace.filter(t=>t.startsWith('root 后台任务回报') && t.includes('第二个完成')).length,1);
    events.length = 0;
    const request = JSON.stringify({type:'prompt',text:'做一份四季的 PPT',requestId:'seasons'});
    ws.send(request);
    await wait(()=>events.some(e=>e.text?.includes('后台制作')));
    ws.send(request);
    await wait(()=>events.some(e=>e.duplicate));
    prompt('还能聊天吗');
    await wait(()=>events.some(e=>e.text==='还在'));
    const during = await connect(id);
    assert.equal(during.background,1);
    assert.equal(during.busy,false);
    assert.ok(!events.some(e=>e.type==='complete'));
    finishSlides();
    await wait(()=>events.some(e=>e.text==='四季演示已完成') && events.at(-1)?.type==='complete');
    const [receipt] = events.filter(e=>e.deck);
    assert.equal(receipt.deck.name,'春天.html');
    assert.equal(receipt.deck.pages,3);
    const path = base+'/v1/sessions/'+id+'/decks/'+receipt.deck.id;
    assert.equal((await fetch(path)).status,401);
    const html = await (await fetch(path,{headers})).text();
    assert.match(html,/data-family="swiss"/);
    assert.ok(html.includes('&lt;script&gt;alert(1)&lt;/script&gt; $&'));
    assert.ok(!html.includes('<script>bad()'));
    assert.ok(!html.includes('https://cdn.jsdelivr.net/'));
    const restored = await connect(id);
    assert.deepEqual(restored.history.filter((r:any)=>r.deck),[{role:'assistant',turn:receipt.turn,text:'四季演示已完成',deck:receipt.deck}]);
    assert.equal(restored.history.filter((r:any)=>r.turn==='seasons').length,2);
    events.length = 0;
    prompt('做一份失败测试的 PPT');
    await wait(()=>events.some(e=>e.text==='未能生成') && events.at(-1)?.type==='complete');
    assert.ok(!events.some(e=>e.deck));
    ws.terminate();
    // Evict the live session. Reopen the journal and retrieve the same artifact.
    await fetch(base+'/v1/sessions/'+id, {method:'DELETE',headers});
    const reopened = await connect(id);
    assert.deepEqual(reopened.history.filter((r:any)=>r.deck), restored.history.filter((r:any)=>r.deck));
    assert.equal(await (await fetch(path,{headers})).text(),html);
  } finally {
    finishSlides();
    if (previous === undefined) delete process.env.THYME_DESKTOP; else process.env.THYME_DESKTOP = previous;
    resume();
    ws.terminate(); await runtime.dispose(); provider.closeAllConnections(); provider.close();
    await rm(dir,{recursive:true,force:true});
  }
});
