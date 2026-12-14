import 'dotenv/config';
import { resolve } from 'node:path';
import { makeServer } from './http.js';
process.umask(0o077);
const { server, dispose } = await makeServer(process.env.STARLIGHT_TOKEN ?? '', resolve(process.env.DATA_DIR ?? '.data'));
const port = Number(process.env.PORT ?? 8080);
server.listen(port, process.env.HOST ?? '127.0.0.1', () => console.log(`thyme Runtime listening on port ${port} (${process.env.RUNTIME_LOCATION ?? 'local-debug'})`));
let stopping = false;
for (const signal of ['SIGTERM', 'SIGINT']) process.on(signal, () => { if (!stopping) { stopping = true; void dispose().then(() => process.exit(0)); } });
