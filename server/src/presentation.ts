import { createHash, randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { rename, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { Type, type Static } from '@sinclair/typebox';

const skill = new URL('../skills/guizang-ppt-skill/', import.meta.url);
const guide = readFileSync(new URL('SKILL.md', skill), 'utf8');
export const presentationRules = `
使用 guizang-ppt-skill 制作单文件 HTML 演示。只用 render_deck 一次提交完整稿件，工具校验失败可修正重试，成功后简短总结。不得虚构链接、数据或生成 pptx。
优先按用户要求。默认 6 页，第一页封面（points 为空），最后一页收束，每页一个论点。标题尽量在 12 个汉字内，lead 一句，points 为 0 至 3 条短语。不要编造具体数据。talk 写三条供演讲者口述的补充，transition 写转场或结束语。图像可作为资料，不承诺嵌入原图。只有缺少主题和资料时才向主会话提问。
${guide.slice(guide.indexOf('## 这个 Skill 做什么'), guide.indexOf('**两种风格共享**'))}
${guide.slice(guide.indexOf('## 核心设计原则'), guide.indexOf('## 参考作品'))}`;

// Clear creation requests bypass a model round trip. Leave questions and
// ambiguous changes to the parent, which can also delegate via subagent.
export function requestsDeck(input: string) {
  const text = input.split('\n\n附件「', 1)[0].replace(/^「[\s\S]*?」\n/, '');
  if (/怎么|怎样|如何|什么是|不要|不需要|不用|别做|取消|停止|大纲|建议|示例|教程|模板|吗[？?]?$|能否|翻译|解释|how (to|do)|don't/i.test(text)) return false;
  return /(?:做|生成|制作|创建|写|出一|整理成|转成|设计|create|make|build|prepare|generate)[^。！？?\n]{0,64}?(?:pptx?|幻灯片|演示文稿|演示稿|powerpoint|slides?\b|slide deck|pitch deck|presentation\b)/i.test(text);
}

const field = (maxLength: number) => Type.String({ minLength: 1, maxLength, pattern: '\\S' });
export const deckSchema = Type.Object({
  style: Type.Union([Type.Literal('magazine'), Type.Literal('swiss')]),
  slides: Type.Array(Type.Object({
    title: field(36), lead: field(90), points: Type.Array(field(48), { maxItems: 3 }),
    talk: Type.Array(field(180), { minItems: 1, maxItems: 5 }), transition: field(120),
  }, { additionalProperties: false }), { minItems: 2, maxItems: 24 }),
}, { additionalProperties: false });
type Deck = Static<typeof deckSchema>;
export type DeckRef = { id: string; name: string; pages: number; outline: string };
const esc = (text: string) => text.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;');
const num = (i: number) => String(i).padStart(2,'0');
const ascii = '<canvas class="ascii-bg" aria-hidden="true"></canvas>';

function section(slide: Deck['slides'][number], index: number, deck: Deck) {
  const page = num(index + 1) + ' / ' + num(deck.slides.length);
  const cover = !index, last = index === deck.slides.length - 1;
  const attr = `data-slide-id="page-${index + 1}"`;
  const title = `<h1 data-anim="title" class="heading">${esc(slide.title)}</h1>`;
  const lead = `<p data-anim="lead" class="summary">${esc(slide.lead)}</p>`;
  const points = slide.points.map((s, i) => `<div data-anim class="point"><small>${num(i+1)}</small>${esc(s)}</div>`);
  const list = points.length ? '<div class="items">' + points.join('') + '</div>' : '';
  if (deck.style === 'magazine') {
    const tone = cover || last ? 'hero dark' : index % 3 ? 'light' : 'dark';
    return `<section class="slide ${tone}" ${attr}><div class="chrome"><span>thyme</span><span>${page}</span></div>
      <div class="story">${title}${lead}${list}</div><div class="foot"><span class="title">${esc(deck.slides[0].title)}</span></div></section>`;
  }
  const chrome = `<div class="chrome-min"><div class="l">thyme</div><div class="r">${page}</div></div>`;
  const wrap = (tone: string, layout: string, body: string) =>
    `<section class="slide ${tone}" data-layout="${layout}" ${attr}><div class="canvas-card">${body}</div></section>`;
  if (cover || (!last && !points.length)) return wrap('accent', cover ? 'SWISS-COVER-ASCII' : 'S09',
    ascii + chrome + `<div class="story">${title}${lead}${list}</div>`);
  if (last || points.length === 1) return wrap('split', last ? 'S10' : 'S03',
    `<div class="split-half"><div class="half b-accent">${last ? ascii : ''}${chrome}${title}</div>
    <div class="half b-grey">${lead}${list}</div></div>`);
  if (points.length === 2) return wrap('light','S08', chrome + title + lead +
    '<div class="duo-compare">' + points.map(p => '<div class="col">'+p+'</div>').join('<div class="vrule"></div>') + '</div>');
  return wrap('light','S05', chrome + title + lead + '<div class="stack-row">' + points.map((p,i) =>
    `<div class="stack-block b-${['accent','grey','ink'][i]}">${p}</div>`).join('') + '</div>');
}

const css = `<style>
.slide {overflow-wrap:anywhere}
.story {flex:1;display:flex;flex-direction:column;justify-content:center;gap:4vh}
.slide .heading {text-wrap:balance;font:450 min(5vw,8vh)/1.12 var(--sans,var(--sans-zh)),sans-serif;letter-spacing:-.03em}
.story .heading {font-size:min(7vw,11vh)}
[data-family=magazine] .heading {font-family:var(--serif-zh),'Songti SC',serif}
.slide .summary {font-size:min(2.2vw,3.8vh);line-height:1.4;max-width:54ch;margin-top:2vh}
.items {display:flex;gap:2vw;margin-top:3vh}
.point {flex:1;border-top:1px solid;padding-top:1.5vh;font-size:min(1.85vw,3.5vh);line-height:1.4}
.point small {display:block;font:500 0.7em monospace;margin-bottom:1vh;opacity:.72}
.slide .split-half .half {position:relative;overflow:hidden;display:flex;flex-direction:column;justify-content:center;padding:5vw}
.half .chrome-min {position:absolute;inset:6vh 5vw auto}
.half .items {flex-direction:column;gap:1.5vh}
.half .point small {display:inline;margin-right:1em}
@media(pointer:coarse),(max-width:900px){#hint{display:none!important}}
@media(max-aspect-ratio:1/1){
.slide .heading {font-size:min(9vw,6vh)}
.story .heading {font-size:min(11vw,7vh)}
.slide .summary {font-size:min(4.5vw,3vh)}
.slide .point {font-size:min(4.1vw,2.6vh)}
.items,.slide .stack-row,.slide .duo-compare {display:flex;flex-direction:column;gap:1.4vh;flex:0;margin-top:3vh}
.slide .point small {display:inline;margin-right:1em}
.slide .stack-block {padding:2vh 3vw;flex:1;justify-content:center}
.slide .stack-row,.slide .duo-compare {flex:1;margin-bottom:5vh}
.slide .stack-block .point {flex:0}
.slide .split-half {grid-template-columns:1fr;grid-template-rows:40% 60%}
.half .chrome-min {top:3vh}
.slide .vrule {display:none}
}
</style>`;

export function renderDeck(deck: Deck) {
  const template = deck.style === 'swiss' ? 'template-swiss.html' : 'template.html';
  const html = readFileSync(new URL('assets/' + template, skill), 'utf8');
  const motion = readFileSync(new URL('assets/motion.min.js', skill), 'base64');
  const notes = deck.slides.map((s,i) => ({ id: 'page-'+(i+1), title:s.title, purpose:s.lead, talk:s.talk, transition:s.transition, minutes:1 }));
  const slides = deck.slides.map((s,i) => section(s,i,deck)).join('\n');
  // Only the pinned template supplies executable markup. Text never enters an
  // attribute, and speaker notes cannot close their containing script tag.
  const output = html.replace(/<link [^>]+>/g, '')
    .replace(/<script src="https:[^>]*><\/script>\s*<script>lucide.createIcons\(\);<\/script>/, '')
    .replace(/let motion;[\s\S]*?if\(motion\)\{/, `const motion = await import('data:text/javascript;base64,${motion}');\nif(motion){`)
    .replace('</head>', css + '</head>')
    .replace('<!DOCTYPE html>', '<!DOCTYPE html>\n<!-- Adapted for thyme from guizang-ppt-skill © 2026 op7418, AGPL-3.0, https://github.com/op7418/guizang-ppt-skill/tree/93d21bf4a73a851907a6eb00acbf30618236667a -->')
    .replace(/<title>.*?<\/title>/, () => `<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline' data:; img-src data:; frame-src 'self'; base-uri 'none'; form-action 'none'">
<title>${esc(deck.slides[0].title)}</title>`)
    .replace(/<div id="deck">[\s\S]*?<div id="nav">/, () => `<div id="deck">\n${slides}\n</div>\n<div id="nav">`)
    .replace(/const SPEAKER_NOTES = \[[\s\S]*?\];\s*window\.__SPEAKER_NOTES__/, () =>
      'const SPEAKER_NOTES = ' + JSON.stringify(notes).replaceAll('<','\\u003c') + ';\nwindow.__SPEAKER_NOTES__');
  if (!output.includes(slides) || !output.includes('const SPEAKER_NOTES = [{') || output.includes('src="https://unpkg.com/'))
    throw new Error('演示模板不匹配，生成失败');
  return output;
}

export async function saveDeck(dir: string, deck: Deck): Promise<DeckRef> {
  const html = renderDeck(deck);
  const id = createHash('sha256').update(html).digest('hex');
  const tmp = join(dir, randomUUID() + '.tmp');
  await writeFile(tmp, html, {mode:0o600});
  await rename(tmp, join(dir, id + '.html'));
  const name = deck.slides[0].title.replace(/[\\/:*?"<>|\x00-\x1f]/g,'-').trim() + '.html';
  return { id, name, pages: deck.slides.length, outline: deck.slides.map(s => [s.title, s.lead, ...s.points].join(' · ')).join('\n') };
}
