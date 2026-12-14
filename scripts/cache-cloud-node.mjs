import { createHash } from 'node:crypto';
import { mkdir, readFile, writeFile, rename } from 'node:fs/promises';
const directory = new URL('../.build/', import.meta.url);
const archive = new URL('node-linux-x64-22.22.0.tgz', directory);
const manifest = new URL('node-linux-x64-22.22.0.json', directory);
await mkdir(directory, { recursive: true });
const npmArchive = new URL('npm-10.9.4.tgz', directory);
const npmValid = data => createHash('sha512').update(data).digest('base64') === 'OnUG836FwboQIbqtefDNlyR0gTHzIfwRfE3DuiNewBvnMnWEpB0VEXwBlFVgqpNzIgYo/MHh3d2Hel/pszapAA==';
if (!npmValid(await readFile(npmArchive).catch(() => Buffer.alloc(0)))) {
  const res = await fetch('https://registry.npmjs.org/npm/-/npm-10.9.4.tgz');
  const data = Buffer.from(await res.arrayBuffer());
  if (!res.ok || !npmValid(data)) throw new Error('npm distribution integrity check failed');
  await writeFile(npmArchive, data);
}
let metadata;
try { metadata = JSON.parse(await readFile(manifest, 'utf8')); }
catch {
  const response = await fetch('https://registry.npmjs.org/node-linux-x64/22.22.0');
  if (!response.ok) throw new Error('Cannot read the pinned Node distribution manifest');
  metadata = await response.json();
  if (metadata.version !== '22.22.0' || !metadata.dist.integrity.startsWith('sha512-') || new URL(metadata.dist.tarball).hostname !== 'registry.npmjs.org') throw new Error('Unexpected Node distribution');
  await writeFile(manifest, JSON.stringify(metadata));
}
const valid = data => 'sha512-' + createHash('sha512').update(data).digest('base64') === metadata.dist.integrity;
try { if (valid(await readFile(archive))) process.exit(0); } catch {}
console.log('Downloading pinned Linux Node distribution for the app bundle…');
const response = await fetch(metadata.dist.tarball);
if (!response.ok) throw new Error('Cannot download Node distribution');
const data = Buffer.from(await response.arrayBuffer());
if (!valid(data)) throw new Error('Node distribution integrity check failed');
const temporary = new URL('node-linux-x64-22.22.0.tgz.tmp', directory);
await writeFile(temporary, data); await rename(temporary, archive);
console.log('Linux Node distribution verified.');
