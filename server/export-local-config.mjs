import 'dotenv/config';
import { writeFile } from 'node:fs/promises';
const agent={provider:{name:'DeepSeek',api:'openai-completions',baseUrl:'https://api.deepseek.com',model:'deepseek-flash',apiKey:process.env.DEEPSEEK_API_KEY??'',vision:true},phone:[],connectors:[]};
if(process.env.E2B_API_KEY&&process.env.E2B_DESKTOP_TEMPLATE)agent.desktop={apiKey:process.env.E2B_API_KEY,apiUrl:process.env.E2B_API_URL,domain:process.env.E2B_DOMAIN,template:process.env.E2B_DESKTOP_TEMPLATE};
await writeFile('../.runtime-connection.json',JSON.stringify({runtimeURL:'http://localhost:8080',runtimeToken:process.env.STARLIGHT_TOKEN??'',gatewayToken:'',agent},null,2),{mode:0o600});
console.log('Local configuration saved privately. Import .runtime-connection.json in Starlight Settings.');
