import type { TSchema } from '@sinclair/typebox';
import type { ImageContent, TextContent } from '@earendil-works/pi-ai';

export interface ToolDefinition {
  name: string;
  label: string;
  description: string;
  parameters: TSchema;
  execute(callId: string, args: unknown, signal?: AbortSignal): Promise<{
    content: (TextContent | ImageContent)[];
    details: object;
  }>;
}
