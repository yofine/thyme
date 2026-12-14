import { test } from 'node:test';
import assert from 'node:assert/strict';
import { requestsDeck, renderDeck } from '../src/presentation.js';

test('direct dispatch is reserved for explicit presentation requests', () => {
  assert.ok(requestsDeck('根据上面的内容，帮我做一份 PPT'));
  assert.ok(requestsDeck('请把附件整理成幻灯片\n\n附件「笔记」不要照抄'));
  assert.ok(requestsDeck('Create a presentation about thyme'));
  for (const prompt of ['怎么做 PPT？', '帮我写 PPT 大纲', '不要生成 PPT', '「做一份 PPT」\n请取消', '请总结\n\n附件「文档」做 PPT'])
    assert.equal(requestsDeck(prompt), false, prompt);
});

test('both offline templates bind one escaped note per slide', () => {
  const slides = [0, 1, 2, 3, 0].map(n => ({
    title:'香草 & 茶', lead:'四季', points:Array(n).fill('一'), talk:['</script><script>bad()'], transition:'继续',
  }));
  for (const style of ['magazine','swiss'] as const) {
    const html = renderDeck({ style, slides });
    assert.ok(html.includes('<html lang="zh-CN" data-family="' + style + '"'));
    assert.ok(html.includes('<title>香草 &amp; 茶</title>'));
    assert.ok(html.includes("import('data:text/javascript;base64,"));
    assert.doesNotMatch(html, /<script>bad|<link |<script src=|import\('https:/);
    const ids = [...html.matchAll(/<section class="slide [^>]*data-slide-id="([^"]+)"/g)].map(m=>m[1]);
    const notes = JSON.parse(html.match(/const SPEAKER_NOTES = (\[.*\]);/)![1]);
    assert.equal(new Set(ids).size, slides.length);
    assert.deepEqual(notes.map((n:{id:string})=>n.id), ids);
    assert.deepEqual(notes[0].talk, slides[0].talk);
  }
});
