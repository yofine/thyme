import { parseEnv } from 'node:util';
import { readFile } from 'node:fs/promises';
import { Sandbox } from 'e2b';
import sdk from '@alicloud/sandbox20260820';
import core from '@alicloud/openapi-core';

const env = parseEnv(await readFile(new URL('.env', import.meta.url), 'utf8').catch(e => {
  if (e.code !== 'ENOENT') throw e;
  return '';
}));
const region = env.ALIBABA_CLOUD_REGION_ID;
const suffix = { sandbox: 'sandbox.aliyuncs.com', fc: 'e2b.fc.aliyuncs.com' }[env.SANDBOX_ENDPOINT];
const ttl = Number(env.SANDBOX_TIMEOUT_SECONDS);
const domain = region + '.' + suffix;
const conn = { domain, apiUrl: 'https://api.' + domain, apiKey: env.E2B_API_KEY, requestTimeoutMs: 15000 };
const template = env.SANDBOX_TEMPLATE;
const management = !!(env.ALIBABA_CLOUD_ACCESS_KEY_ID && env.ALIBABA_CLOUD_ACCESS_KEY_SECRET);
class UserError extends Error {}
function requireValue(ok, message) { if (!ok) throw new UserError(message); }

// GET only. Sandbox.connect can extend the lease or resume a paused sandbox.
async function inspect(id) {
  requireValue(/^[a-z0-9-]{4,96}$/.test(id ?? ''), '需要提供沙箱 ID');
  const response = await fetch(conn.apiUrl + '/sandboxes/' + id, {
    headers: { 'X-API-Key': conn.apiKey }, redirect: 'error', signal: AbortSignal.timeout(15000),
  });
  requireValue(response.ok, '查询沙箱失败 HTTP ' + response.status);
  const s = await response.json();
  requireValue(s.sandboxID === id && (!s.domain || s.domain === domain), '沙箱标识或地域不匹配');
  console.log({ id, template: s.templateID, state: s.state, endAt: s.endAt, idleSeconds: s.sandboxIdleTimeoutInSeconds });
  return s;
}
async function active(id) {
  const s = await inspect(id);
  requireValue(s.state === 'running' && s.envdAccessToken, '只操作运行中的安全沙箱');
  return new Sandbox({ ...conn, sandboxId: id, sandboxDomain: domain, envdVersion: s.envdVersion,
    envdAccessToken: s.envdAccessToken, trafficAccessToken: s.trafficAccessToken });
}

async function main(command, id) {
  requireValue(/^[a-z]{2}(-[a-z0-9]+)+$/.test(region ?? '') && typeof suffix === 'string', '请检查 ops/fc/.env 的地域和服务类型');
  requireValue(Number.isInteger(ttl) && ttl >= 30 && ttl <= 180, '验证超时必须在 30 到 180 秒之间');
  if (command === 'check') return console.log({ domain, template, ttl, apiKeyConfigured: !!conn.apiKey, management });
  if (['templates', 'volumes'].includes(command)) {
    requireValue(management, '原生 OpenAPI 需要管理凭证，推荐临时 STS');
    const client = new sdk.default(new core.$OpenApiUtil.Config({
      regionId: region, endpoint: 'sandbox.' + region + '.aliyuncs.com',
      accessKeyId: env.ALIBABA_CLOUD_ACCESS_KEY_ID, accessKeySecret: env.ALIBABA_CLOUD_ACCESS_KEY_SECRET,
      securityToken: env.ALIBABA_CLOUD_SECURITY_TOKEN || undefined,
    }));
    const params = { maxResults: 20, teamID: env.SANDBOX_TEAM_ID || undefined };
    if (command === 'templates') {
      const { body } = await client.listTemplates(new sdk.ListTemplatesRequest(params));
      return console.table(body.templates?.map(({ name, templateID }) => ({ name, templateID })) ?? []);
    }
    const { body } = await client.listVolumes(new sdk.ListVolumesRequest(params));
    return console.table(body.volumes?.map(({ volumeName, status }) => ({ volumeName, status })) ?? []);
  }
  requireValue(conn.apiKey, '请在 ops/fc/.env 填写 E2B_API_KEY');
  if (command === 'catalog') {
    const result = await fetch(conn.apiUrl + '/templates', {
      headers: { 'X-API-Key': conn.apiKey }, redirect: 'error', signal: AbortSignal.timeout(15000),
    });
    requireValue(result.ok, '模板查询失败 HTTP ' + result.status);
    const items = await result.json();
    return console.table(items.map(({ aliases, buildStatus }) => ({ aliases: aliases.join(', '), buildStatus })));
  }
  if (command === 'list') {
    const items = await Sandbox.list({ ...conn, limit: 50 }).nextItems();
    return console.table(items.map(({ sandboxId, templateId, state, endAt }) => ({ sandboxId, templateId, state, endAt })));
  }
  if (command === 'status') { await inspect(id); return; }
  if (command === 'health') {
    const box = await active(id);
    const { stdout } = await box.commands.run('uname -m; node -v || echo missing; npm -v || echo missing; curl -fsS --max-time 3 http://127.0.0.1:8080/v1/health || true', { timeoutMs: 8000 });
    const [arch, node, npm, data] = stdout.trim().split('\n');
    let ready = false;
    try { ready = JSON.parse(data).agent === 'Pi Durable'; } catch {}
    console.log({ arch, node, npm, piDurable: ready });
    return;
  }
  if (command === 'verify') {
    const box = await active(id);
    const { verify } = await import('./verify.mjs');
    await verify(box);
    return;
  }
  requireValue(command === 'smoke' && !id && template, '可用命令 check / catalog / list / status ID / health ID / verify ID / smoke / templates / volumes');
  const box = await Sandbox.create(template, { ...conn, timeoutMs: ttl * 1000, secure: true,
    network: { allowPublicTraffic: false }, allowInternetAccess: false, metadata: { app: 'thyme', purpose: 'smoke' } });
  console.log({ created: box.sandboxId, ttl });
  try {
    const result = await box.commands.run('printf thyme-ok', { timeoutMs: 8000 });
    requireValue(result.stdout === 'thyme-ok', '执行结果不符');
  } finally {
    const released = await box.kill().catch(() => false);
    requireValue(released, '释放未确认，请立即在控制台检查 ' + box.sandboxId);
    console.log({ released: box.sandboxId });
  }
}
main(...process.argv.slice(2)).catch(error => {
  // Never log raw SDK errors, request headers or provider messages.
  console.error(error instanceof UserError ? error.message : 'FC 操作失败 ' + error.name + ' ' + (error.status ?? error.statusCode ?? ''));
  process.exitCode = 1;
});
