import { readFileSync } from 'node:fs';
import { Type } from '@sinclair/typebox';
import { Value } from '@sinclair/typebox/value';
import type { ToolDefinition } from './tool.js';

const endpoint = 'https://open.feedcoopapi.com/search_api/web_search';
const schema = Type.Object({
  query: Type.String({ minLength: 1, maxLength: 100, description: '简短的公开搜索词。不要包含令牌、账号信息、完整聊天记录或私密内容。' }),
  sites: Type.Optional(Type.Array(Type.String({ maxLength: 253, pattern: '^(?:[a-zA-Z0-9-]+\\.)+[a-zA-Z]{2,}$' }), {
    minItems: 1, maxItems: 20, uniqueItems: true, description: '限定来源时传完整域名，不含协议、端口和路径。'
  })),
  timeRange: Type.Optional(Type.Union([
    ...['OneDay', 'OneWeek', 'OneMonth', 'OneYear'].map(v => Type.Literal(v)),
    Type.String({ pattern: '^\\d{4}-\\d{2}-\\d{2}\\.\\.\\d{4}-\\d{2}-\\d{2}$' })
  ], {
    description: '仅在用户限定发布时间时使用。'
  })),
}, { additionalProperties: false });

// Pass explicit background research through the same durable admission path as
// desktop jobs, so the parent cannot silently broaden or drop user constraints.
export function requestsBackgroundSearch(text: string) {
  const request = text.split('\n\n附件「', 1)[0].trim();
  if (/不要|不需要|不用|别搜|取消|停止|进度|浏览器|云电脑|云桌面|怎么让|如何让/.test(request)) return false;
  return /^(?:请|帮我|麻烦你|在|让|用|开个|启动|一个|通用|子任务|子代理|\s)*(?:后台|异步)(?:用|让|在|帮我|一个|通用|子任务|子代理|执行|进行|去|[，,：:\s])*(?:联网|上网|AI\s*)?(?:搜|查|检索|调研|核实)/i.test(request);
}

const guide = readFileSync(new URL('../skills/ai-search/SKILL.md', import.meta.url), 'utf8')
  .replace(/^---[\s\S]*?\n---\s*/, '').split('<!-- reference -->')[0].trim();

export const searchSection = {
  key: 'thyme-web-search',
  render: () => `今天是${new Date().toISOString().slice(0, 10)}（UTC）。\n${guide}`,
};

export const searchDispatchSection = {
  key: 'thyme-search-dispatch',
  render: () => '普通公开资料检索直接使用 web_search，不需要打开云电脑。用户明确要求操作浏览器时仍走云电脑任务。用户明确要求后台检索时，用 subagent 的 general 原样传递任务和约束，不自行增加交付项。收到后台结果后按用户要求转达，保留原始来源链接，不再重复检索。',
};

type Item = { Title?: string; SiteName?: string; Url?: string; Summary?: string; Snippet?: string; Content?: string; PublishTime?: string };
type ResponseBody = {
  ResponseMetadata?: { Error?: { Code?: string; CodeN?: number } };
  Result?: { ResultCount: number; WebResults?: Item[] } | null;
};

function clean(value: unknown, limit: number) {
  return typeof value === 'string' ? value.replace(/<\/?em>/gi, '').replace(/\s+/g, ' ').trim().slice(0, limit) : '';
}

function results(body: ResponseBody) {
  const err = body?.ResponseMetadata?.Error;
  if (err?.Code === 'invalid_api_key' || err?.CodeN === 700901) throw new Error('AI 搜索密钥无效，请检查豆包搜索 Custom 版密钥。');
  if (err) throw new Error('AI 搜索请求被拒绝，请检查权限和额度。');
  const data = body?.Result;
  if (!data || (!Array.isArray(data.WebResults) && data.ResultCount !== 0))
    throw new Error('AI 搜索返回格式异常。');
  const seen = new Set<string>();
  const sources = [];
  for (const item of data.WebResults ?? []) {
    if (!item || typeof item.Url !== 'string' || item.Url.length > 2048) continue;
    const url = URL.parse(item.Url);
    if (!url || !['http:', 'https:'].includes(url.protocol) || url.username || url.password || seen.has(url.href)) continue;
    // Volcengine's query-relevant passage can follow a long table or preamble.
    // Keep the complete summary, preferentially over the start of the raw page.
    let summary = clean(item.Summary, 4096);
    const excerpt = clean(item.Content, 4096);
    if (!summary) summary = excerpt || clean(item.Snippet, 512);
    // The top result often has a table whose values were elided from Summary.
    else if (!sources.length && excerpt && !summary.includes(excerpt)) {
      summary = excerpt.includes(summary) ? excerpt : summary + '\n正文节选：' + excerpt;
    }
    if (!summary) continue;
    seen.add(url.href);
    sources.push({ title: clean(item.Title, 180), site: clean(item.SiteName, 80) || url.hostname,
      published: clean(item.PublishTime, 40), url: url.href, summary });
    if (sources.length === 5) break;
  }
  return sources;
}

export function webSearch(key: string): ToolDefinition {
  return {
    name: 'web_search', label: 'AI 搜索', parameters: schema,
    description: '用火山引擎豆包搜索查找公开网页、最新消息和可核实的资料。返回来源、发布时间、原文网址和摘要。引用时使用返回的原文链接。',
    async execute(_id, args, signal) {
      signal?.throwIfAborted();
      if (!Value.Check(schema, args) || !args.query.trim()) throw new Error('搜索词应为 1 到 100 个字符。');
      const { query, timeRange, sites } = args;
      if (timeRange?.includes('..')) {
        const [start, end] = timeRange.split('..');
        if (start > end || [start, end].some(day => !Number.isFinite(Date.parse(day)) ||
            new Date(day).toISOString().slice(0, 10) !== day)) throw new Error('请检查搜索的发布日期范围。');
      }
      const timeout = AbortSignal.timeout(15000);
      const requestSignal = signal ? AbortSignal.any([signal, timeout]) : timeout;
      let body: ResponseBody;
      try {
        const response = await fetch(endpoint, {
          method: 'POST', redirect: 'error', signal: requestSignal,
          headers: { Authorization: 'Bearer ' + key, 'Content-Type': 'application/json' },
          body: JSON.stringify({ Query: query.trim(), SearchType: 'web', Count: 5, Filter: { NeedUrl: true, Sites: sites?.join('|') }, TimeRange: timeRange }),
        });
        if (!response.ok) {
          await response.body?.cancel();
          throw new Error();
        }
        body = await response.json() as ResponseBody;
      } catch {
        signal?.throwIfAborted();
        throw new Error(timeout.aborted ? 'AI 搜索超时。' : 'AI 搜索服务暂时不可用。');
      }
      const sources = results(body);
      const text = sources.length ? JSON.stringify({ sources }).replaceAll(key, '[redacted]') : '没有找到可引用的网页。';
      return { content: [{ type: 'text', text }], details: {} };
    },
  };
}
