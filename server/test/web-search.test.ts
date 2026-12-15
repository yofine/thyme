import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { webSearch, requestsBackgroundSearch } from '../src/web-search.js';
import { redact } from '../src/contracts.js';
import { resolveProfile, saveProfile } from '../src/profile.js';

const key = 'search-key-fixture';
test('search keeps the key out of durable profiles, tool output and errors', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'thyme-profile-'));
  t.after(() => rm(dir, { recursive:true, force:true }));
  const profile = { version: 1, provider: { api:'openai-completions', name:'fixture', model:'test', vision:false }, phone:[], connectorNames:[] };
  await assert.rejects(saveProfile(dir, { ...profile, searchApiKey:key }));
  const id = await saveProfile(dir, profile);
  const config = await resolveProfile(dir, id, { provider:{apiKey:'provider', baseUrl:'https://example.com/v1'}, searchApiKey:key, connectors:[] });
  assert.equal(config.searchApiKey, key);
  assert.ok(!(await readFile(join(dir,'profiles',id+'.json'),'utf8')).includes(key));
  assert.ok(!redact(new Error(key), config).includes(key));

  const mock = t.mock.method(globalThis,'fetch', async (url: string, init: RequestInit) => {
    assert.equal(url, 'https://open.feedcoopapi.com/search_api/web_search');
    assert.equal(new Headers(init.headers).get('authorization'), 'Bearer '+key);
    assert.equal(init.redirect, 'error');
    assert.deepEqual(JSON.parse(String(init.body)), { Query:'百里香', SearchType:'web', Count:5, Filter:{NeedUrl:true}, TimeRange:'OneWeek' });
    const item = {Title:'植物', Url:'https://example.com/a', Snippet:'仅展示', Summary:'<em>香草</em> '+key, PublishTime:'2026-01-01'};
    return Response.json({Result:{ResultCount:4, WebResults:[item,item,{...item,Url:'javascript:alert(1)'},{...item,Url:'https://user:pass@example.com'}]}});
  });
  const tool = webSearch(key);
  await assert.rejects(tool.execute('a', {query:' '}));
  await assert.rejects(tool.execute('a', {query:'a'.repeat(101)}));
  await assert.rejects(tool.execute('a', {query:'test'}, AbortSignal.abort()));
  const result = await tool.execute('a',{query:' 百里香 ',timeRange:'OneWeek'});
  assert.equal(mock.mock.callCount(), 1);
  const content = result.content[0];
  assert.ok(content.type === 'text');
  assert.deepEqual(JSON.parse(content.text).sources, [{title:'植物',site:'example.com',published:'2026-01-01',url:'https://example.com/a',summary:'香草 [redacted]'}]);
});

test('Volcengine HTTP 200 with a service error does not look like an empty search', async t => {
  const tool = webSearch(key);
  const responses = [{ResponseMetadata:{Error:{Code:'invalid_api_key',Message:key}},Result:null}, {Result:{ResultCount:0}}, {Result:null}];
  t.mock.method(globalThis, 'fetch', async () => Response.json(responses.shift()));
  await assert.rejects(tool.execute('a',{query:'test'}), /密钥无效/);
  assert.match(JSON.stringify(await tool.execute('b',{query:'test'})), /没有找到/);
  await assert.rejects(tool.execute('c',{query:'test'}), /格式异常/);
});

test('only explicit background searches bypass parent rewriting', () => {
  assert.equal(requestsBackgroundSearch('请在后台用通用子任务联网搜索一次，查官方链接。'), true);
  assert.equal(requestsBackgroundSearch('帮我后台查一下最新资料'), true);
  for (const text of ['联网搜索一下', '如何让后台检索？', '取消后台搜索', '后台搜索进度怎么样', '后台搜索时不要联网', '打开云电脑搜索']) {
    assert.equal(requestsBackgroundSearch(text), false, text);
  }
});

test('the relevant part of a long summary survives, and distinct searches can continue', async t => {
  const summary = '前言'.repeat(850) + '查询词长度 1~100 个字符';
  const request = t.mock.method(globalThis, 'fetch', async () => Response.json({
    Result: { ResultCount: 1, WebResults: [{Title:'参考', Url:'https://example.com', Summary:summary}] }
  }));
  const tool = webSearch(key);
  for (const query of ['接口参数', '计费政策', '版本差异']) {
    assert.match(JSON.stringify(await tool.execute('request', {query})), /查询词长度 1~100/);
  }
  assert.equal(request.mock.callCount(), 3);
});

test('search scopes domains and publication dates and preserves details outside the summary', async t => {
  const request = t.mock.method(globalThis, 'fetch', async (_url: string, init: RequestInit) => {
    const body = JSON.parse(String(init.body));
    assert.deepEqual(body.Filter, {NeedUrl:true, Sites:'example.com|docs.example.com'});
    assert.equal(body.TimeRange, '2026-02-01..2026-02-28');
    return Response.json({Result:{ResultCount:1, WebResults:[{
      Url:'https://example.com/a', Summary:'参数表', Content:'第一个参数在表格里，支持的最长查询长度为一百个字符。'
    }]}});
  });
  const tool = webSearch(key);
  for (const timeRange of ['2026-02-30..2026-04-01', '2026-03-01..2026-02-28']) {
    await assert.rejects(tool.execute('bad', {query:'参数', timeRange}));
  }
  await assert.rejects(tool.execute('bad', {query:'参数', sites:['https://example.com/a']}));
  const result = await tool.execute('ok', {query:'参数', sites:['example.com','docs.example.com'], timeRange:'2026-02-01..2026-02-28'});
  assert.match(JSON.stringify(result.content), /一百个字符/);
  assert.equal(request.mock.callCount(), 1);
});
