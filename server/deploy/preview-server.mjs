import {createServer} from 'node:http';
import {readFile} from 'node:fs/promises';
const origin='http://127.0.0.1:8092';
const routes=new Set(['POST /v1/register','POST /v1/login','POST /v1/logout','GET /v1/membership','POST /v1/membership/trial','POST /v1/membership/reminder','POST /v1/membership/redeem','GET /v1/snapshot','PUT /v1/snapshot']);
createServer(async(req,res)=>{
 const send=(status,body,type='application/json')=>{res.writeHead(status,{'Content-Type':type,'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','Referrer-Policy':'no-referrer'});res.end(body)};
 if(req.headers.host!=='127.0.0.1:8092')return send(403,'{}');
 try{
  if(req.url==='/'&&req.method==='GET')return send(200,await readFile(new URL('../../docs/previews/cloud-live-test.html',import.meta.url)),'text/html; charset=utf-8');
  const path=req.url?.startsWith('/api/')?req.url.slice(4):'';
  if(!routes.has(`${req.method} ${path}`))return send(404,'{}');
  if(req.headers['x-ttm-preview']!=='1'||(req.headers.origin&&req.headers.origin!==origin))return send(403,'{}');
  const chunks=[];let size=0;
  for await(const chunk of req){size+=chunk.length;if(size>65536)return send(413,'{"message":"测试内容过长"}');chunks.push(chunk)}
  const upstream=await fetch('https://api.teacherdesk.top'+path,{method:req.method,headers:{'Content-Type':'application/json',...(req.headers.authorization?{Authorization:req.headers.authorization}:{})},body:['GET','HEAD'].includes(req.method)?undefined:Buffer.concat(chunks),signal:AbortSignal.timeout(20000)});
  send(upstream.status,await upstream.text());
 }catch{send(502,'{"message":"连接服务器失败，请稍后重试"}')}
}).listen(8092,'127.0.0.1',()=>console.log(`Live cloud test: ${origin}`));
