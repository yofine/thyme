import type { ImageContent } from '@earendil-works/pi-ai';
import { HttpError } from './contracts.js';
export function parseImages(raw: unknown, vision: boolean): ImageContent[] {
  if (raw === undefined) return [];
  if (!Array.isArray(raw) || raw.length > 4) throw new HttpError(400, '最多发送 4 张图片');
  if (raw.length && !vision) throw new HttpError(400, '当前模型未启用图片输入');
  let total = 0;
  return raw.map(image => {
    if (!image || !['image/jpeg', 'image/png'].includes(image.mimeType) || typeof image.data !== 'string' || !/^[A-Za-z0-9+/]+={0,2}$/.test(image.data)) throw new HttpError(400, '图片格式无效');
    const bytes = Buffer.from(image.data, 'base64'); total += bytes.length;
    if (bytes.length > 2_000_000 || total > 6_000_000) throw new HttpError(413, '图片过大');
    const signature = bytes.subarray(0, image.mimeType === 'image/png' ? 8 : 2).toString('hex');
    if (signature !== (image.mimeType === 'image/png' ? '89504e470d0a1a0a' : 'ffd8')) throw new HttpError(400, '图片内容与格式不符');
    return { type: 'image', data: image.data, mimeType: image.mimeType };
  });
}
