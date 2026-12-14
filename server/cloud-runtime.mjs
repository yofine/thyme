import 'dotenv/config';
import { Sandbox } from 'e2b';
import { readFile, writeFile, mkdir, unlink, access } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
const region = process.env.E2B_REGION ?? 'cn-hangzhou';
const connection = {apiKey:process.env.E2B_API_KEY,apiUrl:process.env.E2B_API_URL ?? `https://api.${region}.e2b.fc.aliyuncs.com`,domain:process.env.E2B_DOMAIN ?? `${region}.e2b.fc.aliyuncs.com`};
const statePath='../.runtime-state.json';
const mode=process.argv[2] ?? 'verify';
if (!connection.apiKey) throw new Error('Set E2B_API_KEY in server/.env');
if(mode==='stop') {
 const state=JSON.parse(await readFile(statePath,'utf8')); await Sandbox.kill(state.sandboxId,connection); await unlink(statePath); console.log('Runtime sandbox released.'); process.exit(0);
}
if(!['verify','verify-computer','start'].includes(mode)) throw new Error('Usage: cloud-runtime.mjs verify|verify-computer|start|stop');
try { await access(statePath); throw new Error('A managed Runtime state already exists. Run stop before starting another validation or Runtime.'); } catch(error) { if(error.code!=='ENOENT')throw error; }
let sandbox, desktopSession;
const started=Date.now(); let keep=false; const evidence={region,startedAt:new Date().toISOString(),steps:[],released:false};
const log=(step,value)=>{ evidence.steps.push({step,value}); console.log(step,typeof value==='object'?JSON.stringify(value):value); };
const token=process.env.STARLIGHT_TOKEN;
if(!token || token.length<32)throw new Error('Set STARLIGHT_TOKEN (at least 32 characters)');
try {
 execFileSync(process.execPath,['node_modules/typescript/bin/tsc']);
 await mkdir('../.build',{recursive:true});
 execFileSync('tar',['-czf','../.build/starlight-runtime.tar.gz','package.json','package-lock.json','dist','skills']);
 sandbox=await Sandbox.create(process.env.RUNTIME_TEMPLATE ?? 'code-interpreter-v1',{
  ...connection,timeoutMs:mode==='start'?600_000:360_000,secure:true,network:{allowPublicTraffic:false},
  metadata:{app:'starlight',purpose:mode},envs:{STARLIGHT_TOKEN:token,PORT:'8080',HOST:'0.0.0.0',DATA_DIR:'/tmp/starlight-data',RUNTIME_LOCATION:'cloud-sandbox'},
 });
 await writeFile(statePath,JSON.stringify({sandboxId:sandbox.sandboxId}),{mode:0o600});
 log('runtime-created',sandbox.sandboxId);
 await sandbox.files.write('/tmp/starlight-runtime.tar.gz',await readFile('../.build/starlight-runtime.tar.gz'));
 const install=await sandbox.commands.run('mkdir -p /tmp/starlight && tar -xzf /tmp/starlight-runtime.tar.gz -C /tmp/starlight && npm install --prefix /tmp/starlight-node node@22.22.0 --no-audit --no-fund --registry https://registry.npmjs.org && cd /tmp/starlight && PATH=/tmp/starlight-node/node_modules/node/bin:$PATH npm ci --omit=dev --no-audit --no-fund --registry https://registry.npmjs.org', {timeoutMs:180_000});
 if(install.exitCode!==0)throw new Error('Runtime dependency install failed');
 log('runtime-installed','Node 22.22.0 + Pi Durable 1.10.0');
 await sandbox.commands.run('cd /tmp/starlight && /tmp/starlight-node/node_modules/node/bin/node dist/index.js > /tmp/starlight-runtime.log 2>&1', {background:true,timeoutMs:0});
 const ready=await sandbox.commands.run('curl --retry 8 --retry-connrefused --retry-delay 1 --max-time 3 -s -o /dev/null -w "%{http_code}" http://localhost:8080/v1/health',{timeoutMs:15_000}); log('runtime-internal-health',ready.stdout);
 const base=`https://${sandbox.getHost(8080)}`; log('runtime-host',sandbox.getHost(8080));
 const headers={Authorization:`Bearer ${token}`,'e2b-traffic-access-token':sandbox.trafficAccessToken,'Content-Type':'application/json'};
 const api=async(path,body,method=body?'POST':'GET')=>{
  const r=await fetch(base+path,{method,headers,body:body?JSON.stringify(body):undefined,signal:AbortSignal.timeout(120_000)});
  if(!r.ok)throw new Error(`Runtime ${path} returned HTTP ${r.status}: ${(await r.text()).slice(0,500)}`);return r;
 };
 let healthy=false;
 for(let i=0;i<3;i++){try{const r=await api('/v1/health');const v=await r.json();log('cloud-health-response',v);if(v.deployment==='cloud-sandbox'){healthy=true;break;}}catch(e){log('cloud-health-error',e.message);}await new Promise(r=>setTimeout(r,1000));}
 if(!healthy){const r=await sandbox.commands.run('tail -n 15 /tmp/starlight-runtime.log');throw new Error('Cloud Runtime failed to start: '+r.stdout.slice(-1000));}
 const unauth=await fetch(base+'/v1/health'); log('gateway-without-token',unauth.status); if(unauth.status!==403)throw new Error('FC gateway authentication check failed');
 const config={provider:{name:'DeepSeek',api:'openai-completions',baseUrl:'https://api.deepseek.com',model:'deepseek-flash',apiKey:process.env.DEEPSEEK_API_KEY,vision:true},phone:[],connectors:[]};
 if (mode==='verify-computer' || mode==='start') config.desktop={...connection,template:process.env.E2B_DESKTOP_TEMPLATE};
 if(mode==='start') {
  await writeFile('../.runtime-connection.json',JSON.stringify({runtimeURL:base,runtimeToken:token,gatewayToken:sandbox.trafficAccessToken??'',agent:config},null,2),{mode:0o600});
  await writeFile(statePath,JSON.stringify({sandboxId:sandbox.sandboxId,region,expiresAfterSeconds:600}),{mode:0o600});
  keep=true;log('runtime-started','Connection saved privately to .runtime-connection.json; auto expires in 10 minutes. Run stop to release earlier.');
 } else {
  const session=await (await api('/v1/sessions',{config})).json();
  await api(`/v1/sessions/${session.id}/prompt`,{text:mode==='verify-computer' ? 'Open https://example.com in the cloud computer, take a screenshot and report the visible page title. Use only computer screenshot and open_url.' : '只回复：Starlight 云端 Pi 对话验证成功。'});
  let text='';let complete=false;const stream=await api(`/v1/sessions/${session.id}/events?after=0`);const reader=stream.body.getReader();let pending='';const decoder=new TextDecoder();
  while(!complete){const {value,done}=await reader.read();if(done)throw new Error('Unexpected stream end');pending+=decoder.decode(value,{stream:true});let at;
   while((at=pending.indexOf('\n\n'))>=0){const frame=pending.slice(0,at);pending=pending.slice(at+2);const line=frame.split('\n').find(x=>x.startsWith('data: '));if(!line)continue;const e=JSON.parse(line.slice(6));if(e.type==='delta')text+=e.text;if(e.type==='desktop' && e.sandboxId){desktopSession=e.sandboxId;log('desktop-created',e.sandboxId);}if(e.type==='desktop'&&e.status==='released')log('desktop-release-event','released');if(e.type==='screenshot')await writeFile('../docs/cloud-pi-desktop.png',Buffer.from(e.data,'base64'));if(e.type==='approval'){if(e.approval.action!=='computer.open_url'||e.approval.args.text!=='https://example.com')throw new Error('Unexpected approval in validation');await api(`/v1/sessions/${session.id}/approvals/${e.approval.id}`,{allowed:true,result:'Controlled validation approved'});log('computer-approved','https://example.com');}if(e.type==='error')throw new Error(e.message);if(e.type==='complete')complete=true;}
  }
  await reader.cancel();if(!(mode==='verify-computer'?text.includes('Example Domain'):text.includes('验证成功')))throw new Error('DeepSeek did not return expected response');log('cloud-pi-deepseek',text);
  await api(`/v1/sessions/${session.id}`,undefined,'DELETE');
 }
} catch(error){
 let message=error.message??String(error);for(const secret of [connection.apiKey,process.env.DEEPSEEK_API_KEY,token].filter(Boolean))message=message.split(secret).join('[redacted]');
 log('error',message);process.exitCode=1;
} finally {
 if(desktopSession){
  try {
   const info=await fetch(connection.apiUrl+'/sandboxes/'+desktopSession,{headers:{'X-API-KEY':connection.apiKey},signal:AbortSignal.timeout(10_000)});
   log('desktop-after-task',info.status);
   if(info.status!==404){await Sandbox.kill(desktopSession,connection);log('desktop-cleanup',desktopSession);}
  } catch { log('desktop-cleanup-warning','Release check failed; requesting explicit desktop kill.');try{await Sandbox.kill(desktopSession,connection);}catch{process.exitCode=1;log('desktop-cleanup-failed','Check FC console; sandbox TTL remains the final bound.');} }
 }
 if(sandbox&&!keep){
  try {await sandbox.kill();evidence.released=true;log('runtime-released',sandbox.sandboxId);await unlink(statePath).catch(()=>{});}
  catch{process.exitCode=1;log('runtime-cleanup-failed','Check FC console; sandbox TTL remains the final bound.');}
 }
 evidence.elapsedSeconds=Math.round((Date.now()-started)/1000);await mkdir('../docs',{recursive:true});await writeFile(mode==='verify-computer'?'../docs/cloud-computer-verification.json':'../docs/cloud-verification.json',JSON.stringify(evidence,null,2));
}
