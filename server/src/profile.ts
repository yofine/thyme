import { createHash, randomUUID } from 'node:crypto';
import { mkdir, readFile, rename, rm, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { Type, type Static } from '@sinclair/typebox';
import { Value } from '@sinclair/typebox/value';
import { ConfigSchema, HttpError, parseConfig } from './contracts.js';

// Strict allowlist. URLs (even an MCP path can be a credential) stay in memory.
const fields = ConfigSchema.properties;
const strict = { additionalProperties: false };
const Profile = Type.Object({
  version: Type.Literal(1),
  provider: Type.Pick(fields.provider, ['name', 'api', 'model', 'vision'], strict),
  phone: fields.phone,
  desktopTemplate: Type.Optional(Type.String({ minLength: 1, maxLength: 160 })),
  connectorNames: Type.Array(Type.String({ minLength: 1, maxLength: 80 }), { maxItems: 12 }),
}, strict);
const Credentials = Type.Object({
  searchApiKey: fields.searchApiKey,
  provider: Type.Pick(fields.provider, ['apiKey', 'baseUrl'], strict),
  desktop: Type.Optional(Type.Pick(fields.desktop, ['apiKey', 'apiUrl', 'domain'], strict)),
  connectors: Type.Array(Type.Pick(fields.connectors.items, ['url', 'token'], strict), { maxItems: 12 }),
}, strict);
const digest = (data: string) => createHash('sha256').update(data).digest('hex');

export async function saveProfile(dir: string, input: unknown) {
  if (!Value.Check(Profile, input)) throw new HttpError(400, '配置格式无效或包含不允许持久化的字段');
  const data = JSON.stringify(input);
  const id = digest(data);
  const folder = join(dir, 'profiles');
  await mkdir(folder, { recursive: true, mode: 0o700 });
  const path = join(folder, id + '.json');
  const existing = await readFile(path, 'utf8').catch(error => {
    if (error.code !== 'ENOENT') throw error;
  });
  if (existing !== data) {
    const temp = join(folder, randomUUID() + '.tmp');
    try {
      await writeFile(temp, data, { mode: 0o600, flag: 'wx' });
      await rename(temp, path);
    } finally { await rm(temp, { force: true }); }
  }
  return id;
}

export async function resolveProfile(dir: string, id: unknown, credentials: unknown) {
  if (typeof id !== 'string' || !/^[0-9a-f]{64}$/.test(id) || !Value.Check(Credentials, credentials))
    throw new HttpError(400, '配置引用或临时凭证无效');
  const invalid = new HttpError(409, '沙箱配置缺失或已变更，请重新连接');
  const data = await readFile(join(dir, 'profiles', id + '.json'), 'utf8').catch(() => { throw invalid; });
  if (digest(data) !== id) throw invalid;
  const profile: Static<typeof Profile> = JSON.parse(data);
  const shared = process.env.THYME_DESKTOP === 'shared';
  if (!Value.Check(Profile, profile) || profile.connectorNames.length !== credentials.connectors.length ||
      (shared ? !!credentials.desktop : Boolean(profile.desktopTemplate) !== Boolean(credentials.desktop))) throw invalid;
  return parseConfig({
    provider: { ...profile.provider, ...credentials.provider },
    phone: profile.phone,
    ...(credentials.searchApiKey && { searchApiKey: credentials.searchApiKey }),
    ...(credentials.desktop && { desktop: { template: profile.desktopTemplate, ...credentials.desktop } }),
    connectors: credentials.connectors.map((c, i) => ({ ...c, name: profile.connectorNames[i] })),
  });
}
