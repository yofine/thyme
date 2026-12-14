import 'dotenv/config';
import { Sandbox } from '@e2b/desktop';
import { writeFile } from 'node:fs/promises';
const options={apiKey:process.env.E2B_API_KEY,apiUrl:process.env.E2B_API_URL,domain:process.env.E2B_DOMAIN,timeoutMs:180_000,secure:true,network:{allowPublicTraffic:false},resolution:[1280,800]};
let sandbox; const started=Date.now(); const evidence={steps:[],released:false};
try {
 sandbox=await Sandbox.create(process.env.E2B_DESKTOP_TEMPLATE,options);console.log('desktop-created',sandbox.sandboxId);
 await sandbox.launch('google-chrome','https://example.com'); await sandbox.wait(10_000);
 const image=await sandbox.screenshot(); if(image.length<1000)throw new Error('Screenshot is empty');
 await writeFile('../docs/cloud-desktop.png',image);
 evidence.steps.push({step:'launch-and-screenshot',bytes:image.length,sandboxId:sandbox.sandboxId});console.log('desktop-screenshot',image.length);
 await sandbox.moveMouse(640,400);await sandbox.leftClick();
 evidence.steps.push({step:'mouse-control',result:'completed'});console.log('desktop-mouse-control','completed');
} catch(e){let message=e.message;for(const key of [options.apiKey].filter(Boolean))message=message.split(key).join('[redacted]');evidence.error=message;console.error(message);process.exitCode=1;}
finally{if(sandbox){await sandbox.kill();evidence.released=true;console.log('desktop-released',sandbox.sandboxId);}evidence.elapsedSeconds=Math.round((Date.now()-started)/1000);await writeFile('../docs/desktop-verification.json',JSON.stringify(evidence,null,2));}
