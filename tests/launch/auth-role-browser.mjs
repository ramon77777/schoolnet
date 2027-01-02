// Real GoTrue, PostgREST and Chromium; minimal synthetic roles (not school records).
import assert from 'node:assert/strict';
import {createServer,request} from 'node:http';
import {createHmac,randomUUID} from 'node:crypto';
import {spawn,execFileSync} from 'node:child_process';
import {setTimeout as sleep} from 'node:timers/promises';
const origin='http://127.0.0.1:5173', auth='http://127.0.0.1:9999', rest='http://127.0.0.1:54321';
assert.equal(process.env.CI,'true');
assert.equal(process.env.SCHOOLNET_LAUNCH_RECIPE,'disposable-ci');
assert.equal(process.env.PGHOST,'127.0.0.1');
assert.equal(process.env.PGDATABASE,'schoolnet_launch_fixture_ci');
const sql=q=>execFileSync('psql',['-X','-qAt','-v','ON_ERROR_STOP=1','-c',q],{encoding:'utf8',timeout:15000}).trim();
assert.equal(sql('SELECT current_database()'),'schoolnet_launch_fixture_ci');
assert.ok(process.env.BROWSER_JWT_SECRET?.length>=32);
const enc=v=>Buffer.from(JSON.stringify(v)).toString('base64url');
const unsigned=enc({alg:'HS256',typ:'JWT'})+'.'+enc({role:'anon',exp:Math.floor(Date.now()/1000)+3600});
const anon=unsigned+'.'+createHmac('sha256',process.env.BROWSER_JWT_SECRET).update(unsigned).digest('base64url');
const pwd='Launch-fixture-only!2027';
const roles=[
 ['admin','admin','/app/admin/users'],
 ['school_admin','school','/app/school/classes'],
 ['teacher','teacher','/app/teacher/courses'],
 ['student','student','/app/student/courses'],
 ['parent','parent','/app/parent/children'],
];
const accounts=[];
for(const [role,scope,menu] of roles){
 const email=role+'-'+randomUUID()+'@example.com';
 const response=await fetch(auth+'/signup',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email,password:pwd,data:{role:'admin'}})});
 assert.ok(response.ok,'Synthetic signup '+response.status);
 const data=await response.json(),uid=data.user?.id??data.id;
 assert.match(uid,/^[a-f0-9-]{36}$/);
 sql(`INSERT INTO public.profiles(id,role,full_name) VALUES('${uid}','${role}','Fixture ${role}')`);
 accounts.push({role,scope,menu,email,uid});
}
const initial=sql('SELECT jsonb_agg(to_jsonb(p) ORDER BY id) FROM public.profiles p');
const proxy=createServer((req,res)=>{
 const cors={'access-control-allow-origin':origin,'access-control-allow-methods':'GET,POST,PATCH,DELETE,PUT,OPTIONS,HEAD','access-control-allow-headers':req.headers['access-control-request-headers']??'authorization,apikey,content-type','access-control-expose-headers':'Content-Range,Content-Location,Range,Preference-Applied,WWW-Authenticate'};
 if(req.method==='OPTIONS'){res.writeHead(204,cors);return res.end();}
 const prefix=req.url.startsWith('/auth/v1/')?'/auth/v1':req.url.startsWith('/rest/v1/')?'/rest/v1':null;
 if(!prefix){res.writeHead(404,cors);return res.end();}
 const headers={...req.headers,host:prefix==='/auth/v1'?'127.0.0.1:9999':'127.0.0.1:3000'};delete headers.origin;
 const upstream=request({hostname:'127.0.0.1',port:prefix==='/auth/v1'?9999:3000,method:req.method,path:req.url.slice(prefix.length),headers},r=>{res.writeHead(r.statusCode,{...r.headers,...cors});r.pipe(res)});
 upstream.on('error',()=>{if(!res.headersSent)res.writeHead(502,cors);res.end();});req.pipe(upstream);
});
await new Promise(r=>proxy.listen(54321,'127.0.0.1',r));
const children=[];
function launch(cmd,args,env=process.env){const p=spawn(cmd,args,{env,stdio:['ignore','inherit','inherit']});children.push(p);return p;}
async function waitHttp(url){for(let i=0;i<120;i++){try{if((await fetch(url,{signal:AbortSignal.timeout(1000)})).ok)return;}catch{}await sleep(500);}throw Error('Service local indisponible '+url);}
let ws;let passed=0;
try{
 launch(process.execPath,['node_modules/vite/bin/vite.js','--host','127.0.0.1','--port','5173','--strictPort'],{...process.env,VITE_SUPABASE_URL:rest,VITE_SUPABASE_ANON_KEY:anon});
 await waitHttp(origin);
 assert.ok(process.env.BROWSER_CHROME);
 launch(process.env.BROWSER_CHROME,['--headless=new','--no-sandbox','--disable-dev-shm-usage','--disable-background-networking','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1','--remote-debugging-port=9222','--window-size=1440,1100','--user-data-dir='+process.env.RUNNER_TEMP+'/schoolnet-launch-chrome','about:blank']);
 await waitHttp('http://127.0.0.1:9222/json/version');
 const tabs=await (await fetch('http://127.0.0.1:9222/json/list')).json();
 ws=new WebSocket(tabs.find(t=>t.type==='page').webSocketDebuggerUrl);
 await new Promise((r,j)=>{ws.addEventListener('open',r,{once:true});ws.addEventListener('error',j,{once:true});});
 let n=0;const pending=new Map();
 ws.addEventListener('message',e=>{const m=JSON.parse(e.data);if(m.id&&pending.has(m.id)){const [r,j]=pending.get(m.id);pending.delete(m.id);m.error?j(Error(m.error.message)):r(m.result);}});
 const cdp=(method,params={})=>new Promise((r,j)=>{const i=++n;pending.set(i,[r,j]);ws.send(JSON.stringify({id:i,method,params}));});
 const evalJs=async expression=>{const r=await cdp('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true});if(r.exceptionDetails)throw Error(r.exceptionDetails.text);return r.result.value;};
 const until=async(expr,label)=>{for(let i=0;i<90;i++){try{if(await evalJs(expr))return;}catch{}await sleep(500);}throw Error(label+' | '+JSON.stringify(await evalJs('({path:location.pathname,body:document.body.innerText.slice(0,850)})').catch(()=>({}))));};
 const go=path=>cdp('Page.navigate',{url:origin+path});
 const set=(selector,value)=>evalJs(`(()=>{const el=document.querySelector(${JSON.stringify(selector)});if(!el)throw Error('input missing');Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(el,${JSON.stringify(value)});el.dispatchEvent(new Event('input',{bubbles:true}));el.dispatchEvent(new Event('change',{bubbles:true}));return true})()`);
 const pass=label=>{passed++;console.log('PASS '+label);};
 await cdp('Page.enable');await cdp('Runtime.enable');
 await go('/app/guides');await until("location.pathname==='/auth/login' && !!document.querySelector('input[type=email]')",'unauthenticated guard');pass('Anonymous redirected to login');
 for(const a of accounts){
  await cdp('Storage.clearDataForOrigin',{origin,storageTypes:'all'});await go('/auth/login');
  await until("!!document.querySelector('input[type=email]')",'login form');
  await set('input[type=email]',a.email);await set('input[type=password]',pwd);
  await until("!document.querySelector('button[type=submit]').disabled",'submit enabled');
  await evalJs("document.querySelector('button[type=submit]').click(); true");
  await until(`location.pathname.startsWith('/app/${a.scope}/') && !!document.querySelector('a[href="${a.menu}"]')`,'real login/menu '+a.role);
  pass(a.role+' : genuine Auth, profile-sourced role, appropriate menu');
  await go('/app/guides');
  await until("location.pathname==='/app/guides' && document.body.innerText.includes('Guide général d’utilisation') && document.body.innerText.includes('Guide de gestion des établissements')",'shared guides '+a.role);
  pass(a.role+' : shared guides');
  const foreign=a.role==='admin'?'/app/student/dashboard':'/app/admin/dashboard';
  await go(foreign);await until(`location.pathname!=='${foreign}' && location.pathname.startsWith('/app/${a.scope}/') && !!document.querySelector('a[href="${a.menu}"]')`,'cross-role denial '+a.role);
  assert.equal(await evalJs(`!!document.querySelector('a[href="${a.role==='admin'?'/app/student/courses':'/app/admin/users'}"]')`),false);
  pass(a.role+' : foreign workspace blocked');
  await evalJs("(()=>{const b=[...document.querySelectorAll('button')].find(b=>b.innerText.includes('Déconnexion'));if(!b)throw Error('logout absent');b.click();return true})()");
  await until("location.pathname==='/auth/login' || location.pathname==='/'",'logout '+a.role);
  await go('/app/guides');await until("location.pathname==='/auth/login' && !!document.querySelector('input[type=email]')",'post-logout guard');
  pass(a.role+' : logout prevents protected access');
 }
 assert.equal(sql('SELECT jsonb_agg(to_jsonb(p) ORDER BY id) FROM public.profiles p'),initial);
 assert.equal(sql('SELECT count(*) FROM auth.users'),'5');
 pass('Five synthetic profiles unchanged; no school/enrollment tables in fixture');
 console.log('LAUNCH_AUTH_CHECKS='+passed);
} finally{try{ws?.close()}catch{}for(const p of children)p.kill();await new Promise(r=>proxy.close(r));}
