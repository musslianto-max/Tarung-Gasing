/* Server Gasing Dewata: file game, penghubung pemain (PeerJS), dan penyalur pesan (MQTT lewat WebSocket) */
const http=require('http'),fs=require('fs'),path=require('path'),zlib=require('zlib');
const express=require('express'),{ExpressPeerServer}=require('peer'),{Aedes}=require('aedes'),{WebSocketServer,createWebSocketStream}=require('ws');
const WEB=path.resolve(process.env.WEB||'/opt/gasing/web'),PORT=+process.env.PORT||8090,HOST=process.env.HOST||'127.0.0.1';
const TIPE={'.html':'text/html; charset=utf-8','.js':'text/javascript; charset=utf-8','.json':'application/json','.png':'image/png','.mp3':'audio/mpeg','.woff2':'font/woff2','.svg':'image/svg+xml','.webmanifest':'application/manifest+json'};
const SISIP='<script>{const s=location.protocol=="https:",p=+location.port||(s?443:80);self.PEERCFG={host:location.hostname,port:p,path:"/peer",secure:s};self.BROKER=[(s?"wss://":"ws://")+location.host+"/mqtt"]}</script>';
const app=express(),server=http.createServer(app);app.disable('x-powered-by');
let ps;app.use('/peer',ExpressPeerServer(server,{path:'/',createWebSocketServer:()=>ps=new WebSocketServer({noServer:true,maxPayload:65536})}));
app.get('/sehat',(q,r)=>r.type('text').send('ok'));
const isi=new Map;
async function ambil(f){const st=await fs.promises.stat(f);if(!st.isFile())throw 0;const o=isi.get(f);if(o&&o.t===st.mtimeMs&&o.n===st.size)return o;let b=await fs.promises.readFile(f);if(path.basename(f)=='index.html')b=Buffer.from(b.toString().replace(/<head[^>]*>/,m=>m+SISIP));const e=path.extname(f),z=['.html','.js','.json'].includes(e)?await new Promise((a,x)=>zlib.gzip(b,{level:6},(k,v)=>k?x(k):a(v))):null,k={t:st.mtimeMs,n:st.size,b,z,e,tag:'"'+st.size.toString(36)+'-'+Math.round(st.mtimeMs).toString(36)+'"'};isi.set(f,k);return k}
app.use(async(q,r)=>{if(q.method!='GET'&&q.method!='HEAD')return r.status(405).end();let p;try{p=decodeURIComponent(q.path)}catch{return r.status(400).end()}
 if(p.endsWith('/'))p+='index.html';const a=p.split('/').filter(Boolean),f=path.resolve(WEB,...a);if(a.some(x=>x.startsWith('.')||x.includes('\0')||x.includes('\\'))||!f.startsWith(WEB+path.sep)||!TIPE[path.extname(f)])return r.status(404).end();
 try{const k=await ambil(f);r.set({'Content-Type':TIPE[k.e],'Cache-Control':'no-cache',ETag:k.tag,Vary:'Accept-Encoding','X-Content-Type-Options':'nosniff'});if(q.headers['if-none-match']===k.tag)return r.status(304).end();const g=k.z&&/\bgzip\b/.test(q.headers['accept-encoding']||'');if(g)r.set('Content-Encoding','gzip');r.set('Content-Length',String((g?k.z:k.b).length));r.end(q.method=='HEAD'?undefined:g?k.z:k.b)}catch{r.status(404).end()}});
(async()=>{const mq=await Aedes.createBroker({connectTimeout:15000}),boleh=t=>/^gasing-dewata\/[a-z0-9_-]{1,60}\/([a-z0-9]{4,16}|\+)$/i.test(t);
 mq.authorizePublish=(c,p,f)=>f(boleh(p.topic)&&!p.topic.endsWith('+')&&!p.retain&&p.payload.length<=8192?null:new Error('tolak'));mq.authorizeSubscribe=(c,s,f)=>boleh(s.topic)?f(null,s):f(new Error('tolak'));
 const ms=new WebSocketServer({noServer:true,maxPayload:16384,handleProtocols:p=>p.has('mqtt')?'mqtt':false});ms.on('connection',w=>{const d=createWebSocketStream(w);d.on('error',()=>{});mq.handle(d)});
 server.on('upgrade',(q,s,h)=>{s.on('error',()=>{});const p=q.url.split('?')[0],w=p=='/mqtt'?ms:p=='/peer/peerjs'?ps:null;if(!w||w.clients.size>800)return s.destroy();w.handleUpgrade(q,s,h,c=>w.emit('connection',c,q))});
 server.listen(PORT,HOST,()=>console.log('siap di',HOST+':'+PORT))})();
