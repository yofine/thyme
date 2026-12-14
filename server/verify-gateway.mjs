import 'dotenv/config';
import {Sandbox} from 'e2b';
let sandbox;
try{
 sandbox=await Sandbox.create('code-interpreter-v1',{apiKey:process.env.E2B_API_KEY,apiUrl:process.env.E2B_API_URL,domain:process.env.E2B_DOMAIN,timeoutMs:90_000,secure:true,network:{allowPublicTraffic:false}});
 console.log('probe-created',sandbox.sandboxId);
 await sandbox.commands.run('python3 -m http.server 8080 --bind 0.0.0.0',{background:true});
 const internal=await sandbox.commands.run('curl --retry 5 --retry-connrefused --retry-delay 1 --max-time 3 -s -o /dev/null -w "%{http_code}" http://localhost:8080');console.log('internal-http',internal.stdout);
 const host=sandbox.getHost(8080);console.log('public-host',host,'traffic-token-present',Boolean(sandbox.trafficAccessToken));
 for(const [name,headers] of [['traffic',{'e2b-traffic-access-token':sandbox.trafficAccessToken}],['none',{}],['envd',{'X-Access-Token':sandbox.envdAccessToken}]]){
  try{const r=await fetch(`https://${host}/`,{headers,signal:AbortSignal.timeout(8000)});let body=await r.text();for(const secret of [process.env.E2B_API_KEY,sandbox.trafficAccessToken,sandbox.envdAccessToken].filter(Boolean))body=body.split(secret).join('[redacted]');console.log(name,r.status,body.slice(0,250));}catch(e){console.log(name,e.message,e.cause?.code??'');}
 }
}finally{if(sandbox){await sandbox.kill();console.log('probe-released',sandbox.sandboxId);}}
