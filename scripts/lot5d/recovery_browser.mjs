// Real browser UI -> Vite -> local PostgREST / GoTrue -> restricted gateway -> PostgreSQL.
// No credentials or data from any hosted project.
import assert from "node:assert/strict";
import {createServer,request} from "node:http";
import {createHmac,randomUUID} from "node:crypto";
import {spawn,execFileSync} from "node:child_process";
import {writeFileSync,mkdirSync} from "node:fs";
import {setTimeout as sleep} from "node:timers/promises";
import {startRecoveryGateway} from "../../release-candidates/lot5d-year-recovery/gateway/server.mjs";
const origin="http://127.0.0.1:5173", auth="http://127.0.0.1:9999", rest="http://127.0.0.1:54321";
const dir=process.env.RUNNER_TEMP+"/schoolnet-browser-proof";
const sql=q=>execFileSync("psql",["-X","-qAt","-v","ON_ERROR_STOP=1","-c",q],{encoding:"utf8",timeout:15000}).trim();
assert.equal(sql("SELECT current_database()"),"schoolnet_lot5d_recovery_ci");
assert.equal(process.env.CI,"true");
assert.equal(process.env.SCHOOLNET_RECOVERY_BROWSER,"catalog-ci");
const pwd="Schoolnet-browser-fixture-only-2026!", id=()=>randomUUID(), lit=v=>"'"+v+"'";
const baseDate=sql("SELECT current_date");
async function account(role,name,group=null){
 const email=role+"-"+id()+"@example.com";
 const r=await fetch(auth+"/signup",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({email,password:pwd,data:{role:"admin"}})});
 assert.ok(r.ok,"Signup "+r.status);
 const body=await r.json(), uid=body.user?.id ?? body.id;
 assert.match(uid,/^[a-f0-9-]{36}$/);
 assert.equal(sql("SELECT role FROM public.profiles WHERE id="+lit(uid)),"student");
 sql("UPDATE public.profiles SET role="+lit(role)+",full_name="+lit(name)+",class_name="+(group===null?"NULL":lit(group))+" WHERE id="+lit(uid));
 return {uid,email};
}
const old=id(),cur=id(),future=id(),originClass=id(),targetClass=id(),otherClass=id(),officialClass=id(),officialSchool=id();
const admin=await account("admin","Administration centrale recette");
const student=await account("student","Eleve promotion recette","6e A");
const other=await account("student","Eleve preserve recette","6e B");
const official=await account("student","Eleve officiel recette","6e A");
const schoolAdmin=await account("school_admin","Administration locale recette");
const source=id(),preserved=id();
sql(`INSERT INTO public.levels(id,name,order_index) VALUES (6,'6e',100),(7,'5e',110),(8,'4e',120);
INSERT INTO public.school_years(id,name,starts_on,ends_on,is_current) VALUES
 ('${old}','2025-2026',current_date-500,current_date-150,false),
 ('${cur}','2026-2027',current_date-100,current_date+100,true),
 ('${future}','2027-2028',current_date+150,current_date+500,false);
INSERT INTO public.schoolnet_schools(id,code,name,created_by) VALUES ('${officialSchool}','FIX-001','College recette isole','${admin.uid}');
INSERT INTO public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id) VALUES
 ('${originClass}',6,'6e A','2025-2026','${old}','legacy_unclassified',NULL),
 ('${targetClass}',7,'5e A','2026-2027','${cur}','legacy_unclassified',NULL),
 ('${otherClass}',6,'6e B','2026-2027','${cur}','legacy_unclassified',NULL),
 ('${officialClass}',6,'6e A','2026-2027','${cur}','school','${officialSchool}');
INSERT INTO public.schoolnet_school_memberships(school_id,user_id,member_role,assigned_by) VALUES
 ('${officialSchool}','${official.uid}','student','${admin.uid}'),('${officialSchool}','${schoolAdmin.uid}','school_admin','${admin.uid}');
INSERT INTO public.schoolnet_school_student_class_assignments(school_id,class_id,school_year_id,student_id,assigned_by)
 VALUES ('${officialSchool}','${officialClass}','${cur}','${official.uid}','${admin.uid}');
INSERT INTO public.student_enrollments(id,student_id,school_year_id,class_id,status,enrolled_on,created_by) VALUES
 ('${source}','${student.uid}','${old}','${originClass}','active',current_date-200,'${admin.uid}'),
 ('${preserved}','${other.uid}','${cur}','${otherClass}','active',current_date-20,'${admin.uid}');
INSERT INTO public.class_students(class_id,student_id) VALUES ('${originClass}','${student.uid}'),('${otherClass}','${other.uid}');
INSERT INTO public.student_enrollment_documents(enrollment_id,document_type,original_filename,storage_path,mime_type,size_bytes,uploaded_by)
 VALUES ('${source}','previous_report','fixture.pdf','${source}/fixture.pdf','application/pdf',1024,'${admin.uid}');`);
const snapshot=()=>sql(`SELECT jsonb_build_array((SELECT jsonb_agg(to_jsonb(e) ORDER BY id) FROM public.student_enrollments e),
(SELECT jsonb_agg(to_jsonb(c) ORDER BY student_id,class_id) FROM public.class_students c),
(SELECT jsonb_agg(to_jsonb(e) ORDER BY id) FROM public.student_enrollment_events e),
(SELECT jsonb_agg(to_jsonb(y) ORDER BY id) FROM public.school_years y),
(SELECT jsonb_agg(to_jsonb(c) ORDER BY id) FROM public.classes c),
(SELECT jsonb_agg(to_jsonb(p) ORDER BY id) FROM public.profiles p),
(SELECT jsonb_agg(to_jsonb(d) ORDER BY id) FROM public.student_enrollment_documents d),
(SELECT jsonb_agg(to_jsonb(a) ORDER BY id) FROM public.schoolnet_school_student_class_assignments a),
(SELECT jsonb_agg(to_jsonb(r) ORDER BY operation_id) FROM schoolnet_private.lot5d_recovery_receipts r))`);
const unchanged=()=>sql(`SELECT jsonb_build_array((SELECT to_jsonb(e) FROM public.student_enrollments e WHERE id='${preserved}'),
(SELECT to_jsonb(d) FROM public.student_enrollment_documents d WHERE enrollment_id='${source}'),
(SELECT jsonb_agg(to_jsonb(a) ORDER BY id) FROM public.schoolnet_school_student_class_assignments a),
(SELECT jsonb_agg(to_jsonb(y) ORDER BY id) FROM public.school_years y))`);
const initial=snapshot(), protectedInitial=unchanged();
assert.equal(sql("SELECT has_table_privilege('lot5d_browser_gateway','public.student_enrollments','SELECT') OR has_table_privilege('lot5d_browser_gateway','public.student_enrollments','UPDATE') OR has_table_privilege('lot5d_browser_gateway','schoolnet_private.lot5d_recovery_receipts','SELECT')"),"f");
const results=[];
function pass(name){results.push(name);console.log("PASS "+name);}
assert.equal(sql("SELECT has_table_privilege('authenticated','public.student_enrollments','SELECT')"),"f");
pass("Schema relationnel reel, compte Auth cree par trigger, passerelle sans acces tables");
const secret=process.env.BROWSER_JWT_SECRET;
assert.ok(secret?.length>=32);
const enc=v=>Buffer.from(JSON.stringify(v)).toString("base64url");
const unsigned=enc({alg:"HS256",typ:"JWT"})+"."+enc({role:"anon",exp:Math.floor(Date.now()/1000)+7200});
const anon=unsigned+"."+createHmac("sha256",secret).update(unsigned).digest("base64url");
const proxy=createServer((req,res)=>{
 const cors={"access-control-allow-origin":origin,"access-control-allow-methods":"GET,POST,PATCH,DELETE,PUT,OPTIONS,HEAD","access-control-allow-headers":req.headers["access-control-request-headers"]??"authorization,apikey,content-type","access-control-expose-headers":"Content-Range,Content-Location,Range,Preference-Applied,WWW-Authenticate"};
 if(req.method==="OPTIONS"){res.writeHead(204,cors);return res.end();}
 const prefix=req.url.startsWith("/auth/v1/")?"/auth/v1":req.url.startsWith("/rest/v1/")?"/rest/v1":null;
 if(!prefix){res.writeHead(404,cors);return res.end();}
 const headers={...req.headers,host:prefix==="/auth/v1"?"127.0.0.1:9999":"127.0.0.1:3000"};
 delete headers.origin;
 const upstream=request({hostname:"127.0.0.1",port:prefix==="/auth/v1"?9999:3000,method:req.method,path:req.url.slice(prefix.length),headers},r=>{res.writeHead(r.statusCode,{...r.headers,...cors});r.pipe(res)});
 upstream.on("error",()=>{if(!res.headersSent)res.writeHead(502,cors);res.end();});req.pipe(upstream);
});
await new Promise(r=>proxy.listen(54321,"127.0.0.1",r));
const gateway=await startRecoveryGateway();
const children=[];
function launch(cmd,args,env=process.env){
 const p=spawn(cmd,args,{env,stdio:["ignore","ignore","ignore"]});children.push(p);return p;
}
async function waitHttp(url){
 for(let i=0;i<150;i++){try{if((await fetch(url,{signal:AbortSignal.timeout(1000)})).ok)return;}catch{}await sleep(500);}
 throw Error("Service local indisponible "+url);
}
let ws, stale;
try{
 const vite=launch(process.execPath,["node_modules/vite/bin/vite.js","--config","release-candidates/lot5d-year-recovery/vite.recovery.config.ts","--mode","lot5d-recovery"],{...process.env,VITE_SUPABASE_URL:rest,VITE_SUPABASE_ANON_KEY:anon,VITE_SCHOOLNET_LOT5D_RECOVERY_TEST:"isolated-ci"});
 await waitHttp(origin);
 const chrome=process.env.BROWSER_CHROME;
 assert.ok(chrome);
 launch(chrome,["--headless=new","--no-sandbox","--disable-dev-shm-usage","--disable-background-networking","--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1","--remote-debugging-port=9222","--window-size=1440,1100","--user-data-dir="+dir+"/chrome","about:blank"]);
 await waitHttp("http://127.0.0.1:9222/json/version");
 const tabs=await (await fetch("http://127.0.0.1:9222/json/list")).json();
 ws=new WebSocket(tabs.find(t=>t.type==="page").webSocketDebuggerUrl);
 await new Promise((r,j)=>{ws.addEventListener("open",r,{once:true});ws.addEventListener("error",j,{once:true});});
 let n=0;const pending=new Map();
 let transactions=0,statuses=[];
 ws.addEventListener("message",e=>{
  const m=JSON.parse(e.data);
  if(m.id&&pending.has(m.id)){const [r,j]=pending.get(m.id);pending.delete(m.id);m.error?j(Error(m.error.message)):r(m.result);}
  if(m.method==="Network.requestWillBeSent"&&m.params.request.url.endsWith("/api/lot5d/recovery"))transactions++;
  if(m.method==="Network.responseReceived"&&m.params.response.url.endsWith("/api/lot5d/recovery"))statuses.push(m.params.response.status);
 });
 const cdp=(method,params={})=>new Promise((r,j)=>{const i=++n;pending.set(i,[r,j]);ws.send(JSON.stringify({id:i,method,params}));});
 const evaluate=async expression=>{
  const r=await cdp("Runtime.evaluate",{expression,returnByValue:true,awaitPromise:true});
  if(r.exceptionDetails)throw Error("Browser evaluate: "+r.exceptionDetails.text);
  return r.result.value;
 };
 const until=async (expr,label)=>{
  for(let i=0;i<180;i++){try{if(await evaluate(expr))return;}catch{}await sleep(500);}
  const diagnostic=await evaluate("({path:location.pathname,body:document.body.innerText.slice(0,1300)})").catch(()=>({}));
  throw Error(label+" | "+JSON.stringify(diagnostic));
 };
 const go=path=>cdp("Page.navigate",{url:origin+path});
 const set=(selector,value)=>evaluate(`(()=>{const el=document.querySelector(${JSON.stringify(selector)});if(!el)throw Error("input missing");const p=el instanceof HTMLSelectElement?HTMLSelectElement.prototype:HTMLInputElement.prototype;Object.getOwnPropertyDescriptor(p,'value').set.call(el,${JSON.stringify(value)});el.dispatchEvent(new Event('input',{bubbles:true}));el.dispatchEvent(new Event('change',{bubbles:true}));return true})()`);
 const click=expr=>evaluate(`(()=>{const el=${expr};if(!el||el.disabled)throw Error("button absent or disabled");el.click();return true})()`);
 const login=async account=>{
  await go("/auth/login");
  await until("!!document.querySelector('input[type=email]')","login form");
  await set("input[type=email]",account.email);await set("input[type=password]",pwd);
  await until("!document.querySelector('button[type=submit]').disabled","submit enabled");
  await click("document.querySelector('button[type=submit]')");
  await until("location.pathname.startsWith('/app/')","successful real Auth login");
 };
 await cdp("Page.enable");await cdp("Network.enable");await cdp("Runtime.enable");
 await login(schoolAdmin);
 await go("/app/admin/year-rollover");
 await until("document.readyState==='complete' && location.pathname.startsWith('/app/') && !document.body.innerText.includes('Contrôle des années')","local role response");
 await sleep(2500);
 assert.equal(await evaluate("document.body.innerText.includes('Inscriptions de 2025-2026 à vérifier')"),false);
 assert.equal(transactions,0);assert.equal(snapshot(),initial);
 pass("Compte établissement authentifié : reprise centrale non présentée, aucune écriture");
 await cdp("Storage.clearDataForOrigin",{origin,storageTypes:"all"});
 await login(admin);
 await go("/app/admin/year-rollover");
 await until("document.body.innerText.includes('Inscriptions de 2025-2026 à vérifier')","register full count and real policies");
 pass("Connexion centrale réelle, registre historique affiché depuis PostgREST");
 assert.equal(await evaluate("document.querySelector('article select').value"),"pending");
 assert.equal(await evaluate("!!document.querySelector('[aria-label=\"Confirmation isolée\"]')"),false);
 assert.equal(snapshot(),initial);
 pass("Décision vide par défaut, confirmation non disponible");
 await set("article select","re_enroll");
 await until("document.querySelectorAll('article select').length===2","class selector");
 assert.equal(await evaluate("Array.from(document.querySelectorAll('article select')[1].options).map(o=>o.textContent).join('|')"),"Choisir la classe|5e A");
 await evaluate(`(()=>{const el=document.querySelectorAll('article select')[1];Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype,'value').set.call(el,${JSON.stringify(targetClass)});el.dispatchEvent(new Event('change',{bubbles:true}));return true})()`);
 await until("!!document.querySelector('[aria-label=\"Confirmation isolée\"]')","confirmation appears");
 const confirmButton="document.querySelector('[aria-label=\"Confirmation isolée\"] button')";
 assert.equal(await evaluate(confirmButton+".disabled"),true);
 await set("article input[type=date]",baseDate);
 assert.equal(await evaluate(confirmButton+".disabled"),true);
 assert.equal(snapshot(),initial);assert.equal(transactions,0);
 pass("5e A seule proposée ; date seule ne permet pas la mutation");
 await click("document.querySelector('article input[type=checkbox]')");
 await until("!"+confirmButton+".disabled","explicit confirmation enabled");
 // A second SQL transaction pins a snapshot from before confirmation.
 // The guard must reject loss of history even under REPEATABLE READ.
 stale=spawn("psql",["-X","-qAt","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose"],{stdio:["pipe","pipe","pipe"]});
 children.push(stale);
 let staleOut="",staleErr="";
 stale.stdout.setEncoding("utf8");stale.stderr.setEncoding("utf8");
 const staleDone=new Promise(r=>stale.on("close",code=>r(code)));
 const staleReady=new Promise((r,j)=>{
  stale.stdout.on("data",chunk=>{staleOut+=chunk;if(staleOut.includes("SNAPSHOT_READY"))r();});
  stale.stderr.on("data",chunk=>staleErr+=chunk);
  stale.on("error",j);stale.on("close",code=>j(Error("Stale transaction exited before test "+code)));
 });
 stale.stdin.write("BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT count(*) FROM public.student_enrollments; SELECT 'SNAPSHOT_READY';\n");
 await Promise.race([staleReady,sleep(10000).then(()=>{throw Error("Snapshot readiness timeout")})]);
 await click(confirmButton);
 await until("document.body.innerText.includes('Reprise confirmée par le serveur')","confirmation HTTP");
 assert.equal(transactions,1);assert.deepEqual(statuses,[200]);
 assert.equal(sql(`SELECT status FROM public.student_enrollments WHERE id='${source}'`),"completed");
 assert.equal(sql(`SELECT count(*) FROM public.student_enrollments WHERE student_id='${student.uid}' AND school_year_id='${cur}' AND class_id='${targetClass}' AND status='active' AND enrolled_on='${baseDate}'`),"1");
 assert.equal(sql(`SELECT count(*) FROM public.class_students WHERE student_id='${student.uid}'`),"2");
 assert.equal(sql(`SELECT class_name FROM public.profiles WHERE id='${student.uid}'`),"5e A");
 assert.equal(sql(`SELECT count(*) FROM public.student_enrollment_events WHERE enrollment_id='${source}' AND to_status='completed' AND actor_id='${admin.uid}'`),"1");
 assert.equal(sql("SELECT count(*) FROM schoolnet_private.lot5d_recovery_receipts"),"1");
 assert.equal(unchanged(),protectedInitial);
 pass("HTTP 200, dossier ancien clôturé, nouvelle inscription active, historique, document, année et autres dossiers préservés");
 mkdirSync(dir,{recursive:true});
 const capture=await cdp("Page.captureScreenshot",{format:"png",captureBeyondViewport:false});
 writeFileSync(dir+"/confirmation.png",Buffer.from(capture.data,"base64"));
 await click("Array.from(document.querySelectorAll('button')).find(b=>b.textContent.includes('Actualiser le registre'))");
 await until("!document.body.innerText.includes('Inscriptions de 2025-2026 à vérifier')","refresh after recovery");
 assert.equal(transactions,1);
 pass("Actualisation : absence de nouvelle reprise, une seule demande réseau");
 const after=snapshot();
 // Read-only browser token is used inside the browser; never print it.
 // Real RPC through PostgREST + GoTrue, not a superuser SQL impersonation.
 const guardedRpc=async(name,payload)=>{
  const response=await evaluate(`(async()=>{const session=Object.keys(localStorage).map(k=>{try{return JSON.parse(localStorage[k])}catch{return null}}).find(v=>v?.access_token);if(!session)throw Error("real Auth session absent");const r=await fetch("${rest}/rest/v1/rpc/${name}",{method:"POST",headers:{Authorization:"Bearer "+session.access_token,apikey:${JSON.stringify(anon)},"Content-Type":"application/json"},body:JSON.stringify(${JSON.stringify(payload)})});return {status:r.status,body:await r.json()}})()`);
  assert.equal(response.status,403,name);
  assert.equal(response.body.code,"42501",name);
  assert.match(response.body.message,/LOT5D_HISTORY_LOCK/,name);
  assert.equal(snapshot(),after);
  pass("RPC navigateur "+name+" : refus explicite 403, historique intact");
 };
 await guardedRpc("admin_set_student_enrollment_status",{p_enrollment_id:source,p_status:"cancelled",p_note:"fixture annulée"});
 await guardedRpc("admin_upsert_student_enrollment",{p_student_id:student.uid,p_class_id:originClass,p_enrolled_on:baseDate,p_admission_type:"continuing",p_previous_school:null,p_notes:"fixture réécrite"});
 await guardedRpc("admin_upsert_student_enrollment_with_gender",{p_student_id:student.uid,p_class_id:originClass,p_enrolled_on:baseDate,p_admission_type:"continuing",p_previous_school:null,p_notes:null,p_gender:"female"});
 await guardedRpc("admin_set_current_school_year",{p_school_year_id:old});
 function expectGuard(label,q){
  let denied=false;
  try{execFileSync("psql",["-X","-qAt","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose","-c","BEGIN; "+q+"; ROLLBACK;"],{encoding:"utf8",timeout:15000,stdio:["ignore","pipe","pipe"]});}
  catch(e){assert.match(String(e.stderr),/42501: LOT5D_HISTORY_LOCK/,label);denied=true;}
  assert.ok(denied,label);assert.equal(snapshot(),after);pass(label);
 }
 expectGuard("Suppression directe du lien historique refusée, même par le propriétaire du banc de test",`DELETE FROM public.class_students WHERE class_id='${originClass}' AND student_id='${student.uid}'`);
 expectGuard("Modification directe du dossier historique refusée",`UPDATE public.student_enrollments SET notes='fixture' WHERE id='${source}'`);
 expectGuard("Suppression du dossier historique refusée",`DELETE FROM public.student_enrollments WHERE id='${source}'`);
 expectGuard("Suppression du journal historique refusée",`DELETE FROM public.student_enrollment_events WHERE enrollment_id='${source}'`);
 expectGuard("Suppression de la métadonnée de pièce refusée",`DELETE FROM public.student_enrollment_documents WHERE enrollment_id='${source}'`);
 expectGuard("Réécriture de l'identité de la classe historique refusée",`UPDATE public.classes SET name='6e Z' WHERE id='${originClass}'`);
 expectGuard("Réécriture du calendrier historique refusée",`UPDATE public.school_years SET starts_on=starts_on-1 WHERE id='${old}'`);
 expectGuard("Suppression du reçu historique refusée",`DELETE FROM schoolnet_private.lot5d_recovery_receipts`);
 expectGuard("Purge de la table des reçus refusée",`TRUNCATE schoolnet_private.lot5d_recovery_receipts`);
 // Stale transaction has not seen the receipt. FOR SHARE on the changed
 // enrollment must cause 40001 (or the guard itself to refuse). No commit.
 stale.stdin.end(`DELETE FROM public.class_students WHERE class_id='${originClass}' AND student_id='${student.uid}'; COMMIT;\n`);
 assert.notEqual(await staleDone,0);
 assert.match(staleErr,/40001|42501: LOT5D_HISTORY_LOCK/);
 assert.equal(snapshot(),after);
 pass("Transaction REPEATABLE READ antérieure à la confirmation : suppression bloquée");
 // Real previously authorized current-year RPC remains usable. Rollback proof SQL.
 const stillWorks=sql(`BEGIN; SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claim.sub','${admin.uid}',true);
 SELECT public.admin_upsert_student_enrollment('${other.uid}','${otherClass}',current_date,'continuing',NULL,'fixture correction courante');
 RESET ROLE; SELECT notes FROM public.student_enrollments WHERE id='${preserved}'; ROLLBACK;`);
 assert.match(stillWorks,/fixture correction courante/);assert.equal(snapshot(),after);
 pass("Modification normale d'un autre dossier courant toujours possible, preuve sous ROLLBACK");
 assert.equal(sql("SELECT has_function_privilege('authenticated','schoolnet_private.lot5d_history_assert_source(uuid)','EXECUTE') OR has_function_privilege('service_role','schoolnet_private.lot5d_history_guard_row()','EXECUTE')"),"f");
 pass("Fonctions de protection privées : aucun EXECUTE des rôles API");
 writeFileSync(dir+"/results.json",JSON.stringify({results,transactions,statuses,scope:"19 tables de catalogue, aucune donnée réelle; Storage binaire hors périmètre",legacyBypass:false},null,2));
 console.log("BROWSER QUALIFICATION: "+results.length+" contrôles, contournement legacy bloqué.");
}finally{
 ws?.close();for(const p of children)p.kill();gateway.close();proxy.close();
}
