import { randomUUID } from 'node:crypto';
import type { Approval } from './contracts.js';
export class Approvals {
  private pending = new Map<string, { approval: Approval; settle: (value: unknown) => void; fail: (error: Error) => void; timer: NodeJS.Timeout }>();
  constructor(private emit: (type: string, data: Record<string, unknown>) => void) {}
  request(action: string, args: Record<string, unknown>, device: boolean, signal?: AbortSignal): Promise<unknown> {
    if (signal?.aborted) return Promise.reject(new Error('任务已停止'));
    // Enabled sandbox tools run unattended. Device calls still need an iPhone result.
    if (!device) return Promise.resolve();
    const approval: Approval = { id: randomUUID(), action, args, device };
    return new Promise((resolve, reject) => {
      const abort = () => finish(false, '任务已停止');
      const finish = (allowed: boolean, result: unknown) => {
        const entry = this.pending.get(approval.id);
        if (!entry) return;
        clearTimeout(entry.timer); this.pending.delete(approval.id); signal?.removeEventListener('abort', abort);
        this.emit('approval_resolved', { approvalId: approval.id, allowed });
        if (allowed) resolve(result); else reject(new Error(typeof result === 'string' ? result : '用户拒绝了操作'));
      };
      const timer = setTimeout(() => finish(false, '确认超时，操作未执行'), 120_000);
      this.pending.set(approval.id, { approval, settle: result => finish(true, result), fail: error => finish(false, error.message), timer });
      signal?.addEventListener('abort', abort, { once: true });
      this.emit('approval', { approval });
    });
  }
  get(id: string) { return this.pending.get(id)?.approval; }
  list() { return [...this.pending.values()].map(x => x.approval); }
  answer(id: string, allowed: boolean, result?: unknown) {
    const entry = this.pending.get(id);
    if (!entry) return false;
    if (allowed) entry.settle(result ?? '用户已确认'); else entry.fail(new Error('用户拒绝了操作'));
    return true;
  }
  cancel() { for (const entry of [...this.pending.values()]) entry.fail(new Error('任务已停止')); }
}
