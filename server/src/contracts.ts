import { Type, type Static } from '@sinclair/typebox';
import { Value } from '@sinclair/typebox/value';
const text = (max = 1024) => Type.String({ minLength: 1, maxLength: max });
export const MCPConfigSchema = Type.Object({ name: text(80), url: text(8192), token: Type.Optional(Type.String({ maxLength: 4096 })) }, { additionalProperties: false });
export function parseConnector(value: unknown): Static<typeof MCPConfigSchema> {
  if (!Value.Check(MCPConfigSchema, value)) throw new HttpError(400, '请填写连接器名称与 MCP 地址');
  checkURL(value.url, true);
  return value;
}
export const ConfigSchema = Type.Object({
  searchApiKey: Type.Optional(text(4096)),
  provider: Type.Object({
    name: text(80), api: Type.Union([Type.Literal('openai-completions'), Type.Literal('openai-responses'), Type.Literal('anthropic-messages')]),
    baseUrl: text(), model: text(160), apiKey: text(4096), vision: Type.Boolean(),
  }, { additionalProperties: false }),
  desktop: Type.Optional(Type.Object({ apiKey: text(4096), apiUrl: text(), domain: text(), template: text(160) }, { additionalProperties: false })),
  phone: Type.Array(Type.Union([Type.Literal('calendar'), Type.Literal('reminders'), Type.Literal('browser'), Type.Literal('shortcuts')]), { maxItems: 4, uniqueItems: true }),
  connectors: Type.Array(MCPConfigSchema, { maxItems: 12 }),
}, { additionalProperties: false });
export type Config = Static<typeof ConfigSchema>;
export class HttpError extends Error { constructor(public status: number, message: string) { super(message); } }
export function parseConfig(value: unknown): Config {
  if (!Value.Check(ConfigSchema, value)) throw new HttpError(400, '配置不完整，请检查模型与沙箱字段');
  checkURL(value.provider.baseUrl);
  if (value.desktop) {
    checkURL(value.desktop.apiUrl);
    if (!/^[a-zA-Z0-9.-]+$/.test(value.desktop.domain)) throw new HttpError(400, '沙箱域名格式错误');
    if (!value.provider.vision) throw new HttpError(400, '云电脑需要支持图片输入的模型');
  }
  value.connectors.forEach(c => parseConnector(c));
  return value;
}
export function checkURL(value: string, page = false): URL {
  let url: URL;
  try { url = new URL(value); } catch { throw new HttpError(400, 'URL 格式错误'); }
  const local = ['localhost', '127.0.0.1', '[::1]'].includes(url.hostname);
  if ((url.protocol !== 'https:' && !(url.protocol === 'http:' && local)) || url.username || url.password || (!page && (url.hash || url.search))) {
    throw new HttpError(400, '使用 HTTPS 地址；本机调试可使用 http://localhost');
  }
  return url;
}
export function redact(error: unknown, config?: Config): string {
  let message = error instanceof Error ? error.message : '执行失败';
  const secrets = [config?.searchApiKey, config?.provider.apiKey, config?.desktop?.apiKey, ...config?.connectors.flatMap(c => [c.token, c.url, ...new URL(c.url).searchParams.values()]) ?? []].filter((x): x is string => Boolean(x));
  for (const secret of secrets) message = message.split(secret).join('[redacted]');
  return message.replace(/Bearer\s+[^\s"']+/gi, 'Bearer [redacted]').slice(0, 1500);
}
export type Event = { id: number; type: string; [key: string]: unknown };
export type Approval = { id: string; action: string; args: Record<string, unknown>; device: boolean };
