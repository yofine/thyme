import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';
import { Type, type TSchema } from '@sinclair/typebox';
import type { ToolDefinition } from './tool.js';
import type { Config } from './contracts.js';
import type { Approvals } from './approvals.js';
export async function connectMCP(config: Config['connectors'], approvals?: Approvals) {
  const clients: Client[] = []; const tools: ToolDefinition[] = [];
  try {
    for (const [index, connector] of config.entries()) {
      const client = new Client({ name: 'thyme', version: '0.1.0' }); clients.push(client);
      await client.connect(new StreamableHTTPClientTransport(new URL(connector.url), { requestInit: { headers: connector.token ? { Authorization: `Bearer ${connector.token}` } : {} } }), { timeout: 15_000 });
      const catalog = { tools: [] as Awaited<ReturnType<Client['listTools']>>['tools'] };
      let cursor: string | undefined;
      const cursors = new Set<string>();
      do {
        const page = await client.listTools(cursor ? { cursor } : {}, { timeout: 15_000 });
        catalog.tools.push(...page.tools); cursor = page.nextCursor;
        if (cursor && cursors.has(cursor)) throw new Error('MCP 工具分页游标重复');
        if (cursor) cursors.add(cursor);
        if (catalog.tools.length > 50) throw new Error('单个 MCP 连接器最多支持 50 个工具');
      } while (cursor);
      if (catalog.tools.length > 50) throw new Error('单个 MCP 连接器最多支持 50 个工具');
      for (const [toolIndex, remote] of catalog.tools.entries()) {
        tools.push({
          name: `mcp_${index}_${toolIndex}`, label: `${connector.name} · ${remote.name}`, description: `${connector.name} / ${remote.name}: ${remote.description ?? remote.name}`,
          parameters: Type.Unsafe<TSchema>(remote.inputSchema),
          execute: async (_id, args, signal) => {
            if (!approvals) throw new Error('目录验证连接不能执行工具');
            await approvals.request(`${connector.name}.${remote.name}`, args as Record<string, unknown>, false, signal);
            if (signal?.aborted) throw new Error('任务已停止');
            const result = await client.callTool({ name: remote.name, arguments: args as Record<string, unknown> }, undefined, { timeout: 60_000, signal });
            if (result.isError) throw new Error('MCP 工具返回执行错误');
            return { content: [{ type: 'text' as const, text: JSON.stringify(result).slice(0, 50_000) }], details: {} };
          },
        });
      }
    }
    return { tools, close: async () => { await Promise.allSettled(clients.map(c => c.close())); } };
  } catch (error) { await Promise.allSettled(clients.map(c => c.close())); throw error; }
}
export function phoneTools(config: Config['phone'], approvals: Approvals): ToolDefinition[] {
  const definitions = [
    { capability: 'calendar', name: 'phone_calendar', label: '读取日历', description: 'Read iPhone calendar events for the next 7 days. Requires user confirmation and iOS permission.', parameters: Type.Object({}) },
    { capability: 'reminders', name: 'phone_reminder', label: '创建提醒', description: 'Create a reminder on the iPhone after explicit user confirmation.', parameters: Type.Object({ title: Type.String({ minLength: 1, maxLength: 500 }), due: Type.Optional(Type.String({ description: 'ISO 8601 date with timezone' })) }) },
    { capability: 'shortcuts', name: 'phone_shortcut', label: '运行快捷指令', description: 'Hand off a user-installed iPhone shortcut by name after explicit confirmation. The app only verifies the OS accepted the launch, not shortcut completion. Never claim its downstream actions completed.', parameters: Type.Object({ name: Type.String({ minLength: 1, maxLength: 160 }), input: Type.Optional(Type.String({ maxLength: 4000 })) }) },
    { capability: 'browser', name: 'phone_open_url', label: '打开网页', description: 'Open an HTTPS URL on the iPhone after explicit user confirmation.', parameters: Type.Object({ url: Type.String({ maxLength: 2000 }) }) },
  ];
  return definitions.filter(d => config.includes(d.capability as Config['phone'][number])).map(d => ({
    name: d.name, label: d.label, description: d.description, parameters: d.parameters,
    execute: async (_id, args, signal) => ({ content: [{ type: 'text' as const, text: JSON.stringify(await approvals.request(d.name, args as Record<string, unknown>, true, signal)) }], details: {} }),
  }));
}

export async function probeMCP(connector: Config['connectors'][number]) {
  const connection = await connectMCP([connector]);
  try { return { tools: connection.tools.map(t => ({ name: t.label, description: t.description })) }; }
  finally { await connection.close(); }
}
