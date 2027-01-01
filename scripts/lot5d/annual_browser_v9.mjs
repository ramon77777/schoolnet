// Browser/HTTP/GoTrue/PostgreSQL qualification. This script has no hosted mode.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";
import {spawn} from "node:child_process";
import {setTimeout as sleep} from "node:timers/promises";
import {Pool} from "pg";
import {startAnnualGateway,guardAnnualEnvironment} from "../../release-candidates/lot5d-annual-decisions/gateway.mjs";
guardAnnualEnvironment();
const origin="http://127.0.0.1:5173",auth="http://127.0.0.1:9999";
const y="20252025-2025-4025-8025-202520252025",next="20262026-2026-4026-8026-202620262026";
const fixturePassword="Annual-fixture-"+randomUUID()+"!Aa9";
const pool=new Pool({host:"127.0.0.1",port:5432,database:"schoolnet_lot5d_ci",user:"postgres",password:"schoolnet_fixture_only",max:2});
const sql=(q,a=[])=>pool.query(q,a);
const one=async(q,a=[]) => Object.values((await sql(q,a)).rows[0])[0];
const check=(b,name)=>{assert.ok(b,name);console.log("PASS "+name);};
let gateway,vite,browser;
async function account(role,label){
 const email="annual-"+randomUUID()+"@example.test";
 const r=await fetch(auth+"/signup",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({email,password:fixturePassword,data:{role:"admin"}})});
 assert.ok(r.ok,"GoTrue signup");
 const login=await fetch(auth+"/token?grant_type=password",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({email,password:fixturePassword})});
 assert.equal(login.status,200,"GoTrue login");
 const session=await login.json();assert.equal(session.user.user_metadata.role,"admin");
 const uid=session.user.id;assert.match(uid,/^[0-9a-f-]{36}$/);
 await sql("INSERT INTO public.profiles(id,role,full_name) VALUES($1,$2,$3)",[uid,role,label]);
 return {uid,email,token:session.access_token};
}
async function request(token,name,args,opts={}){
 const r=await fetch(origin+"/api/lot5d/annual",{method:"POST",headers:{"content-type":"application/json",origin:opts.origin??origin,...(token?{authorization:"Bearer "+token}:{})},body:JSON.stringify({name,args}),signal:AbortSignal.timeout(15000)});
 assert.equal(r.headers.get("cache-control"),"no-store");
 return {status:r.status,body:await r.json()};
}
const command=(enrollment,action,version,decision=null,klass=null,note=null)=>({p_enrollment:enrollment,p_target:next,p_action:action,p_version:version,p_decision:decision,p_class:klass,p_note:note});
const list={p_target:next,p_after:null,p_limit:50};
const snapshot=()=>one("SELECT jsonb_build_array((SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.student_enrollments x),(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.student_enrollment_events x),(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.school_years x),(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.schoolnet_school_student_class_assignments x),(SELECT jsonb_agg(to_jsonb(x) ORDER BY class_id,student_id) FROM public.class_students x),(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.profiles x),(SELECT jsonb_agg(to_jsonb(x) ORDER BY parent_id,student_id) FROM public.parent_links x),(SELECT jsonb_agg(to_jsonb(x) ORDER BY request_id) FROM public.public_enrollment_request_resolutions x),(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.classes x),(SELECT jsonb_agg(to_jsonb(x) ORDER BY school_id,user_id) FROM public.schoolnet_school_memberships x),(SELECT jsonb_agg(to_jsonb(x) ORDER BY id) FROM public.schoolnet_schools x))");
async function waitHttp(url){for(let i=0;i<80;i++){try{if((await fetch(url,{signal:AbortSignal.timeout(1000)})).ok)return;}catch{}await sleep(500);}throw Error("Service local indisponible "+url);}
try{
 assert.equal(await one("SELECT current_database()"),"schoolnet_lot5d_ci");
 const original=await snapshot();
 const admin=await account("admin","Admin recette"),localA=await account("school_admin","Responsable A"),localB=await account("school_admin","Responsable B"),parent=await account("parent","Parent lié"),foreign=await account("parent","Parent non lié"),learner=await account("student","Élève non habilité");
 const schoolA=randomUUID(),schoolB=randomUUID(),a1=randomUUID(),a2=randomUUID(),b1=randomUUID(),b2=randomUUID(),f1=randomUUID(),f2=randomUUID();
 const stA=randomUUID(),stB=randomUUID(),stF=randomUUID(),enA=randomUUID(),enB=randomUUID(),enF=randomUUID();
 const legacy=await one("SELECT id FROM public.student_enrollments LIMIT 1");
 const c=await pool.connect();
 try{
  await c.query("BEGIN");
  await c.query("SELECT set_config('request.jwt.claim.sub',$1,true)",[admin.uid]);
  for(const [id,name,cl] of [[stA,"Apprenant fictif A","6e A"],[stB,"Apprenant fictif B","6e B"],[stF,"Apprenant fictif SG","6e libre"]])await c.query("INSERT INTO public.profiles(id,role,full_name,class_name) VALUES($1,'student',$2,$3)",[id,name,cl]);
  for(const id of [schoolA,schoolB])await c.query("INSERT INTO public.schoolnet_schools VALUES($1,'active')",[id]);
  for(const [school,id,role] of [[schoolA,localA.uid,"school_admin"],[schoolB,localB.uid,"school_admin"],[schoolA,stA,"student"],[schoolB,stB,"student"]])await c.query("INSERT INTO public.schoolnet_school_memberships VALUES($1,$2,$3,'active',NULL)",[school,id,role]);
  for(const [id,level,name,year,yearId,context,school,cap] of [[a1,6,"6e A","2025-2026",y,"school",schoolA,null],[a2,7,"5e A","2026-2027",next,"school",schoolA,null],[b1,6,"6e B","2025-2026",y,"school",schoolB,null],[b2,7,"5e B","2026-2027",next,"school",schoolB,null],[f1,6,"6e libre","2025-2026",y,"free_group",null,15],[f2,7,"5e libre","2026-2027",next,"free_group",null,15]])await c.query("INSERT INTO public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id,max_students) VALUES($1,$2,$3,$4,$5,$6,$7,$8)",[id,level,name,year,yearId,context,school,cap]);
  for(const [id,student,klass,school] of [[enA,stA,a1,schoolA],[enB,stB,b1,schoolB]]){
   await c.query("INSERT INTO public.student_enrollments(id,student_id,school_year_id,class_id,status) VALUES($1,$2,$3,$4,'active')",[id,student,y,klass]);
   await c.query("INSERT INTO public.schoolnet_school_student_class_assignments(school_id,class_id,school_year_id,student_id) VALUES($1,$2,$3,$4)",[school,klass,y,student]);
  }
  await c.query("INSERT INTO schoolnet_private.sg_admission_intents VALUES(txid_current(),gen_random_uuid(),$1,$2)",[stF,f1]);
  await c.query("INSERT INTO public.student_enrollments(id,student_id,school_year_id,class_id,status) VALUES($1,$2,$3,$4,'active')",[enF,stF,y,f1]);
  await c.query("INSERT INTO public.class_students(class_id,student_id) VALUES($1,$2)",[f1,stF]);
  await c.query("DELETE FROM schoolnet_private.sg_admission_intents WHERE transaction_id=txid_current()");
  await c.query("UPDATE public.profiles SET child_ids=ARRAY[$1::uuid] WHERE id=$2",[stF,parent.uid]);
  await c.query("INSERT INTO public.parent_links VALUES($1,$2,'parent')",[parent.uid,stF]);
  await c.query("INSERT INTO public.public_enrollment_request_resolutions VALUES(gen_random_uuid(),'student_enrollment',$1,$2,$3,'Vérification fictive initiale',$4,now())",[parent.uid,stF,enF,admin.uid]);
  await c.query("COMMIT");
 }catch(e){await c.query("ROLLBACK");throw e;}finally{c.release();}
 const before=await snapshot();
 check(await one("SELECT NOT has_schema_privilege('lot5d_annual_gateway_ci','public','USAGE') AND NOT has_table_privilege('lot5d_annual_gateway_ci','public.student_enrollments','UPDATE') AND NOT has_table_privilege('lot5d_annual_gateway_ci','schoolnet_private.annual_rollover_decisions_v9','SELECT') AND NOT has_function_privilege('lot5d_annual_gateway_ci','schoolnet_private.annual_rollover_action_v9(uuid,uuid,text,integer,text,uuid,text)','EXECUTE') AND NOT has_function_privilege('authenticated','schoolnet_private.annual_session_dispatch_v9(uuid,uuid,bigint,text,jsonb)','EXECUTE')"),"EXT-C01 passerelle privée et rôle SQL minimal");
 gateway=await startAnnualGateway();
 vite=spawn(process.execPath,["node_modules/vite/bin/vite.js","--config","release-candidates/lot5d-annual-decisions/vite.config.ts","--mode","lot5d-annual-ci"],{env:process.env,stdio:["ignore","inherit","inherit"]});
 await waitHttp(origin);
 const denied=async(token,name,args,status,opts)=>assert.equal((await request(token,name,args,opts)).status,status);
 await denied(null,"annual_bootstrap_v9",{},401);
 await denied("bad.token.signature","annual_bootstrap_v9",{},401);
 await denied(learner.token,"annual_bootstrap_v9",{},403);
 await denied(admin.token,"annual_bootstrap_v9",{},403,{origin:"https://example.test"});
 await denied(parent.token,"annual_rollover_action_v9",{...command(enF,"confirm",0),actor:admin.uid},422);
 await denied(admin.token,"annual_rollover_finalize_v9",{},422);
 check((await request(foreign.token,"annual_rollover_list_v9",list)).body.length===0,"EXT-C02 jetons, rôles, origine et opérations non autorisés refusés");
 const {chromium}=await import(process.env.SCHOOLNET_PLAYWRIGHT_MODULE);
 browser=await chromium.launch({executablePath:process.env.SCHOOLNET_CHROME_PATH,headless:true,args:["--no-sandbox","--disable-dev-shm-usage","--disable-background-networking","--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1"]});
 const page=await browser.newPage({viewport:{width:1200,height:900}});
 const errors=[];page.on("pageerror",e=>errors.push(e.message));
 const visible=async locator=>locator.waitFor({state:"visible",timeout:20000});
 const card=name=>page.getByRole("article").filter({has:page.getByRole("heading",{name,exact:true})});
 let browserToken=null;
 async function enter(user,role){
  await page.goto(origin);await visible(page.getByRole("heading",{name:"Connexion à la recette"}));
  await page.getByLabel("Adresse e-mail").fill(user.email);
  await page.getByLabel("Mot de passe").fill(fixturePassword);
  const loginResponse=page.waitForResponse(r=>r.url().includes("/auth/v1/token?grant_type=password")&&r.request().method()==="POST");
  await page.getByRole("button",{name:"Se connecter"}).click();
  const authResult=await loginResponse;assert.ok(authResult.ok(),"browser login");browserToken=(await authResult.json()).access_token;
  await visible(page.getByText(role,{exact:true}));
  await visible(page.getByRole("heading",{name:"Préparation des réinscriptions"}));
 }
 async function leave(){
  const logoutResponse=page.waitForResponse(r=>r.url().includes("/auth/v1/logout?scope=local")&&r.request().method()==="POST");
  await page.getByRole("button",{name:"Déconnexion"}).click();
  assert.ok((await logoutResponse).ok(),"browser logout");
  await visible(page.getByRole("heading",{name:"Connexion à la recette"}));
  await denied(browserToken,"annual_bootstrap_v9",{},401);browserToken=null;
 }
 async function proposal(name,decision,klass){
  const item=card(name);await visible(item);
  await item.getByLabel("Décision envisagée").selectOption(decision);
  if(klass)await item.getByLabel("Classe cible").selectOption(klass);
  await item.getByRole("button",{name:"Enregistrer la proposition"}).click();
  await visible(item.getByText("Proposée · v1",{exact:true}));
 }
 async function approve(name,button,version,note){
  const item=card(name);if(note)await item.getByLabel("Note de vérification familiale").fill(note);
  await item.getByRole("checkbox").check();
  await item.getByRole("button",{name:button,exact:true}).click();
  await visible(item.getByText("Vérifiée · v"+version,{exact:true}));
 }
 await enter(localA,"Responsable d’établissement");
 await visible(card("Apprenant fictif A"));
 assert.equal(await card("Apprenant fictif B").count(),0);assert.equal(await card("Apprenant fictif SG").count(),0);
 await denied(localA.token,"annual_rollover_action_v9",command(enB,"propose",0,"re_enroll",b2),403);
 await proposal("Apprenant fictif A","re_enroll",a2);await approve("Apprenant fictif A","Valider la décision",2);
 await denied(localA.token,"annual_rollover_action_v9",command(enA,"propose",0,"leave"),409);
 await leave();
 check(true,"EXT-C03 navigateur responsable A, isolation et version périmée");
 await enter(localB,"Responsable d’établissement");await visible(card("Apprenant fictif B"));assert.equal(await card("Apprenant fictif A").count(),0);
 await proposal("Apprenant fictif B","re_enroll",b2);await approve("Apprenant fictif B","Valider la décision",2);await leave();
 check(true,"EXT-C04 navigateur responsable B, décision propre à l’établissement");
 await enter(admin,"Super Administrateur");await visible(card("Apprenant fictif SG"));await visible(card("Eleve fictif 1"));
 assert.equal(await card("Apprenant fictif A").getByRole("button",{name:"Enregistrer la proposition"}).count(),0);
 await denied(admin.token,"annual_rollover_action_v9",command(enA,"approve",2),403);
 await proposal("Eleve fictif 1","leave");await approve("Eleve fictif 1","Valider la décision",2);
 await proposal("Apprenant fictif SG","re_enroll",f2);
 await page.getByRole("button",{name:"Contrôler la préparation globale"}).click();
 await visible(page.getByText("Préparation incomplète : vérifiez les décisions, habilitations et capacités.",{exact:true}));
 await leave();check(true,"EXT-C05 navigateur administration centrale et contrôle incomplet");
 await enter(parent,"Parent / Tuteur");await visible(card("Apprenant fictif SG"));assert.equal(await card("Apprenant fictif A").count(),0);
 assert.equal(await page.getByLabel("Note de vérification familiale").count(),0);
 assert.equal(await card("Apprenant fictif SG").getByRole("button",{name:"Enregistrer la proposition"}).count(),0);
 await denied(foreign.token,"annual_rollover_action_v9",command(enF,"confirm",1),403);
 await card("Apprenant fictif SG").getByRole("checkbox").check();
 await card("Apprenant fictif SG").getByRole("button",{name:"Confirmer la décision"}).click();
 await visible(card("Apprenant fictif SG").getByText("Confirmée par la famille · v2",{exact:true}));
 await leave();check(true,"EXT-C06 navigateur famille liée, confirmation et accès croisés refusés");
 await enter(admin,"Super Administrateur");await visible(card("Apprenant fictif SG").getByText("Confirmée par la famille · v2",{exact:true}));
 await approve("Apprenant fictif SG","Vérifier et valider",3,"Vérification familiale fictive navigateur");
 await page.getByRole("button",{name:"Contrôler la préparation globale"}).click();
 await visible(page.getByText("4 dossiers contrôlés. Préparation vérifiée, sans autorisation de bascule.",{exact:true}));
 assert.equal(await page.getByRole("button",{name:/basculer|exécuter|activer/i}).count(),0);
 await leave();check(true,"EXT-C07 vérification administrative et plan global sans bascule");
 const claims=JSON.parse(Buffer.from(parent.token.split(".")[1],"base64url").toString("utf8"));
 await sql("DELETE FROM auth.sessions WHERE id=$1",[claims.session_id]);
 await denied(parent.token,"annual_rollover_list_v9",list,401);
 // Live membership revocation is effective on every HTTP access, not only on logout.
 await sql("UPDATE public.schoolnet_school_memberships SET status='revoked',revoked_at=now() WHERE user_id=$1",[localA.uid]);
 await denied(localA.token,"annual_rollover_action_v9",command(enA,"propose",2,"leave"),403);
 await denied(admin.token,"annual_rollover_ready_v9",{p_source:y,p_target:next},422);
 await sql("UPDATE public.schoolnet_school_memberships SET status='active',revoked_at=NULL WHERE user_id=$1",[localA.uid]);
 check((await request(admin.token,"annual_rollover_ready_v9",{p_source:y,p_target:next})).status===200,"EXT-C08 sessions révoquées, mandats révoqués et restauration du mandat fictif");
 assert.deepEqual(await snapshot(),before);
 assert.equal(await one("SELECT count(*) FROM schoolnet_private.annual_rollover_decision_events_v9"),"9");
 assert.equal(await one("SELECT count(*) FROM schoolnet_private.sg_admission_intents"),"0");
 assert.deepEqual(errors,[]);
 check(true,"EXT-C09 historique versionné, empreintes métier intactes et aucune erreur navigateur");
 // HTTP clients use independent transactions: remove only the generated
 // fixture UUIDs, then check against the original disposable catalog.
 const cleanup=await pool.connect();
 const enrollments=[enA,enB,enF],accounts=[admin,localA,localB,parent,foreign,learner].map(a=>a.uid),students=[stA,stB,stF],schools=[schoolA,schoolB],classes=[a1,a2,b1,b2,f1,f2];
 try{
  await cleanup.query("BEGIN");
  await cleanup.query("DELETE FROM schoolnet_private.annual_rollover_decision_events_v9 WHERE source_enrollment_id=ANY($1::uuid[])",[[...enrollments,legacy]]);
  await cleanup.query("DELETE FROM schoolnet_private.annual_rollover_decisions_v9 WHERE source_enrollment_id=ANY($1::uuid[])",[[...enrollments,legacy]]);
  await cleanup.query("DELETE FROM public.public_enrollment_request_resolutions WHERE enrollment_id=ANY($1::uuid[])",[enrollments]);
  await cleanup.query("DELETE FROM public.parent_links WHERE parent_id=$1 AND student_id=$2",[parent.uid,stF]);
  await cleanup.query("DELETE FROM public.student_enrollment_events WHERE enrollment_id=ANY($1::uuid[])",[enrollments]);
  await cleanup.query("DELETE FROM public.student_enrollments WHERE id=ANY($1::uuid[])",[enrollments]);
  await cleanup.query("DELETE FROM public.class_students WHERE student_id=ANY($1::uuid[]) AND class_id=ANY($2::uuid[])",[students,classes]);
  await cleanup.query("DELETE FROM public.schoolnet_school_student_class_assignments WHERE school_id=ANY($1::uuid[])",[schools]);
  await cleanup.query("DELETE FROM public.schoolnet_school_memberships WHERE school_id=ANY($1::uuid[])",[schools]);
  await cleanup.query("DELETE FROM public.classes WHERE id=ANY($1::uuid[])",[classes]);
  await cleanup.query("DELETE FROM public.schoolnet_schools WHERE id=ANY($1::uuid[])",[schools]);
  await cleanup.query("DELETE FROM public.profiles WHERE id=ANY($1::uuid[])",[[...accounts,...students]]);
  await cleanup.query("DELETE FROM auth.users WHERE id=ANY($1::uuid[])",[accounts]);
  await cleanup.query("COMMIT");
 }catch(e){await cleanup.query("ROLLBACK");throw e;}finally{cleanup.release();}
 assert.deepEqual(await snapshot(),original);
 assert.equal(await one("SELECT count(*) FROM auth.users WHERE id=ANY($1::uuid[])",[accounts]),"0");
 assert.equal(await one("SELECT count(*) FROM schoolnet_private.annual_rollover_decisions_v9"),"0");
 assert.equal(await one("SELECT count(*) FROM schoolnet_private.annual_rollover_decision_events_v9"),"0");
 check(true,"EXT-C10 comptes et données fictifs retirés, catalogue initial retrouvé");
}finally{
 if(browser)await browser.close();
 if(vite)vite.kill("SIGTERM");
 if(gateway)await gateway.close();
 await pool.end();
}
