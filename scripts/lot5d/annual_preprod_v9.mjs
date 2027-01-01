// Authenticated, owner-only recipe on a disposable PG17 database. No hosted calls.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";
import {readFile} from "node:fs/promises";
import {setTimeout as sleep} from "node:timers/promises";
import {Pool} from "pg";
import {guardAnnualEnvironment,verifyAnnualIdentity} from "../../release-candidates/lot5d-annual-decisions/gateway.mjs";
guardAnnualEnvironment();
const pool=new Pool({host:"127.0.0.1",port:5432,database:"schoolnet_lot5d_ci",user:"postgres",password:"schoolnet_fixture_only",max:24,statement_timeout:120000,connectionTimeoutMillis:3000});
const y="20252025-2025-4025-8025-202520252025",next="20262026-2026-4026-8026-202620262026",operation=randomUUID();
const one=async(sql,args=[],c=pool)=>Object.values((await c.query(sql,args)).rows[0])[0];
const pass=(name)=>console.log("PASS PREPROD "+name);
let token,uid;
async function operator(work){
 const id=await verifyAnnualIdentity(token);
 if(id.status||id.actor!==uid)throw Error("Session non vérifiée");
 const c=await pool.connect();
 try{
  await c.query("BEGIN");
  const session=async()=>assert.equal(await one("SELECT count(*)::int FROM auth.sessions WHERE id=$1 AND user_id=$2 AND (not_after IS NULL OR not_after>clock_timestamp())",[id.session,id.actor],c),1,"Session inactive");
  // Lock the real session row on the disposable database, consistently with EXT-C.
  assert.equal((await c.query("SELECT id FROM auth.sessions WHERE id=$1 AND user_id=$2 FOR SHARE",[id.session,id.actor])).rowCount,1);
  await session();
  await c.query("SELECT set_config('request.jwt.claim.sub',$1,true)",[id.actor]);
  assert.equal(await one("SELECT schoolnet_private.annual_central_v9(auth.uid()) AND public.is_admin()",[],c),true);
  const result=await work(c);
  assert.ok(id.expiry>Date.now()/1000);
  await session();await c.query("COMMIT");return result;
 }catch(e){await c.query("ROLLBACK");throw e;}finally{c.release();}
}
const plan=c=>one("SELECT schoolnet_private.annual_execution_plan_v9($1,$2)",[y,next],c);
const finalize=(c,digest)=>one("SELECT schoolnet_private.finalize_lot5d_scoped_annual_v9($1,$2,'2026-2027',$3,$4,$5)",[y,next,uid,operation,digest],c);
const history=`SELECT jsonb_build_object(
 'source', (SELECT md5(jsonb_agg(to_jsonb(e)-'status'-'updated_by'-'updated_at' ORDER BY id)::text) FROM public.student_enrollments e WHERE school_year_id=$1),
 'initial_events',(SELECT md5(jsonb_agg(to_jsonb(v) ORDER BY v.id)::text) FROM public.student_enrollment_events v JOIN public.student_enrollments e ON e.id=v.enrollment_id WHERE e.school_year_id=$1 AND v.event_type='created'),
 'roster',(SELECT md5(jsonb_agg(to_jsonb(r) ORDER BY r.class_id,r.student_id)::text) FROM public.class_students r JOIN public.classes c ON c.id=r.class_id WHERE c.school_year_id=$1),
 'assignments',(SELECT md5(jsonb_agg(to_jsonb(a) ORDER BY id)::text) FROM public.schoolnet_school_student_class_assignments a WHERE school_year_id=$1),
 'teachers',(SELECT md5(jsonb_agg(to_jsonb(t) ORDER BY id)::text) FROM public.schoolnet_school_teacher_subject_assignments t),
 'memberships',(SELECT md5(jsonb_agg(to_jsonb(m) ORDER BY id)::text) FROM public.schoolnet_school_memberships m),
 'families',(SELECT md5(jsonb_agg(to_jsonb(l) ORDER BY id)::text) FROM public.parent_links l),
 'resolutions',(SELECT md5(jsonb_agg(to_jsonb(r) ORDER BY request_id)::text) FROM public.public_enrollment_request_resolutions r),
 'profiles',(SELECT md5(jsonb_agg(to_jsonb(p)-'class_name'-'updated_at' ORDER BY id)::text) FROM public.profiles p),
 'classes',(SELECT md5(jsonb_agg(to_jsonb(c) ORDER BY id)::text) FROM public.classes c),
 'decisions',(SELECT md5(jsonb_agg(to_jsonb(d) ORDER BY source_enrollment_id)::text) FROM schoolnet_private.annual_rollover_decisions_v9 d),
 'decision_events',(SELECT md5(jsonb_agg(to_jsonb(v) ORDER BY source_enrollment_id,version)::text) FROM schoolnet_private.annual_rollover_decision_events_v9 v))`;
const state=async(c=pool)=>one("SELECT jsonb_build_array((SELECT id FROM public.school_years WHERE is_current),(SELECT count(*) FROM public.student_enrollments WHERE school_year_id=$1 AND status='active'),(SELECT count(*) FROM public.student_enrollments WHERE school_year_id=$2 AND status='active'))",[y,next],c);
const old=[y,1000,0],fresh=[next,0,900];
try{
 assert.equal(await one("SELECT current_database()"),"schoolnet_lot5d_ci");
 assert.equal(await one("SELECT current_setting('server_version_num')::int BETWEEN 170000 AND 179999"),true);
 const credentials={email:"preprod-"+randomUUID()+"@example.test",password:"Fixture-"+randomUUID()+"!Aa9"};
 const signup=await fetch("http://127.0.0.1:9999/signup",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify(credentials)});
 assert.ok(signup.ok,"GoTrue signup");
 const login=await fetch("http://127.0.0.1:9999/token?grant_type=password",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify(credentials)});
 assert.ok(login.ok,"GoTrue login");const account=await login.json();token=account.access_token;uid=account.user.id;
 assert.equal((await verifyAnnualIdentity(token)).actor,uid);
 await pool.query("INSERT INTO public.profiles(id,role,full_name) VALUES($1,'admin','Opérateur préproduction fictif')",[uid]);
 pass("01 GoTrue authentique et base isolée PG17");
 let t=performance.now();
 await operator(async c=>c.query(await readFile(new URL("./seed_annual_preprod_v9.sql",import.meta.url),"utf8")));
 console.log("PREPROD seed_ms="+Math.round(performance.now()-t));
 await pool.query("ANALYZE");
 assert.deepEqual(await state(),old);
 assert.deepEqual((await pool.query("SELECT learning_context,count(*)::int n FROM schoolnet_private.annual_rollover_decisions_v9 GROUP BY 1 ORDER BY 1")).rows,[{learning_context:"free_group",n:300},{learning_context:"legacy_unclassified",n:200},{learning_context:"school",n:500}]);
 assert.equal(await one("SELECT count(*)::int FROM schoolnet_private.annual_rollover_decision_events_v9"),2300);
 pass("02 1000 dossiers: 500 établissement, 300 SG, 200 historiques; 2300 décisions journalisées");
 const agent=await one("SELECT approved_by FROM schoolnet_private.annual_rollover_decisions_v9 WHERE learning_context='school' LIMIT 1");
 for(const [column,value] of [["deleted_at","now()"],["is_anonymous","true"],["banned_until","now()+interval '1 hour'"]]){
  await operator(async c=>{
   await c.query("SAVEPOINT test_identity");
   await c.query("UPDATE auth.users SET "+column+"="+value+" WHERE id=$1",[agent]);
   await assert.rejects(()=>plan(c),{code:"22023"});
   await c.query("ROLLBACK TO SAVEPOINT test_identity");
  });
 }
 pass("03 compte local supprimé, anonyme ou suspendu: plan refusé");
 await operator(async c=>{
  await c.query("SAVEPOINT historic");
  const prior=randomUUID(),klass=randomUUID(),student="22222222-2222-4222-8222-222222222222";
  await c.query("INSERT INTO public.school_years(id,name,starts_on,ends_on,is_current) VALUES($1,'2024-2025','2024-09-01','2025-07-31',false)",[prior]);
  await c.query("INSERT INTO public.classes(id,level_id,name,school_year,school_year_id) VALUES($1,6,'6e QA ancienne','2024-2025',$2)",[klass,prior]);
  await c.query("INSERT INTO public.student_enrollments(student_id,school_year_id,class_id,status) VALUES($1,$2,$3,'active')",[student,prior,klass]);
  await c.query("INSERT INTO public.class_students(class_id,student_id) VALUES($1,$2)",[klass,student]);
  await assert.rejects(()=>plan(c),{code:"22023"});
  await c.query("ROLLBACK TO SAVEPOINT historic");
 });
 pass("04 inscription ancienne active bloque la bascule");
 t=performance.now();const p=await operator(plan);
 console.log("PREPROD plan_ms="+Math.round(performance.now()-t));
 assert.equal(p.source_count,1000);assert.equal(p.re_enroll,800);assert.equal(p.repeat,100);assert.equal(p.leave,100);
 const before=await one(history,[y]);
 await assert.rejects(()=>operator(c=>finalize(c,"0".repeat(64))),{code:"40001"});
 assert.deepEqual(await state(),old);
 assert.equal(await one("SELECT count(*)::int FROM public.school_year_rollover_runs"),0);
 pass("05 plan 800 promotions, 100 redoublements, 100 départs; empreinte périmée refusée");
 const samples=[];let done=false;
 let readersStarted=0;
 const reader=async()=>{
  const c=await pool.connect();
  try{
   assert.deepEqual(await state(c),old);readersStarted++;
   do{
    const ts=performance.now(),s=await state(c);samples.push(performance.now()-ts);
    assert.ok(JSON.stringify(s)===JSON.stringify(old)||JSON.stringify(s)===JSON.stringify(fresh),"État intermédiaire visible");
    await sleep(10);
   }while(!done);
   assert.deepEqual(await state(c),fresh);
  }finally{c.release();}
 };
 const readers=Array.from({length:20},()=>reader());const allReaders=Promise.all(readers);
 // Attach rejection immediately; wait for all reader connections before finalization.
 allReaders.catch(()=>{done=true;});
 try{
  for(let i=0;readersStarted<20&&i<300;i++)await sleep(10);
  assert.equal(readersStarted,20);
  t=performance.now();const result=await operator(async c=>{const r=await finalize(c,p.plan_digest);await sleep(300);return r;});
  console.log("PREPROD execution_ms="+Math.round(performance.now()-t));
  assert.equal(result.source_count,1000);
  assert.deepEqual(await operator(c=>finalize(c,p.plan_digest)),result);
 }finally{done=true;await allReaders;}
 samples.sort((a,b)=>a-b);
 console.log("PREPROD readers=20 samples="+samples.length+" p95_ms="+Math.round(samples[Math.floor(samples.length*.95)]));
 pass("06 bascule atomique, 20 lecteurs simultanés, rejeu idempotent");
 assert.deepEqual(await state(),fresh);
 assert.deepEqual(await one(history,[y]),before);
 assert.deepEqual(await one(`SELECT jsonb_build_array(
  (SELECT count(*) FROM public.student_enrollments WHERE school_year_id=$1 AND status='completed'),
  (SELECT count(*) FROM public.school_year_rollover_audit WHERE source_year_id=$1),
  (SELECT count(*) FROM public.schoolnet_school_student_class_assignments WHERE school_year_id=$2 AND status='active'),
  (SELECT count(*) FROM public.class_students r JOIN public.classes c ON c.id=r.class_id WHERE c.school_year_id=$2),
  (SELECT count(*) FROM public.student_enrollment_events v JOIN public.student_enrollments e ON e.id=v.enrollment_id WHERE e.school_year_id=$1 AND v.event_type='status_changed'),
  (SELECT count(*) FROM schoolnet_private.s4e1_authority_events),
  (SELECT count(*) FROM schoolnet_private.annual_execution_receipts_v9),
  (SELECT count(*) FROM schoolnet_private.annual_sg_permits_v9)+(SELECT count(*) FROM schoolnet_private.sg_admission_intents)+(SELECT count(*) FROM schoolnet_private.lot5d_year_switch_permits))`,[y,next]),[1000,1000,450,450,1000,2,1,0]);
 pass("07 historique, liens, affectations, décisions et autres projections préservés; invalidation S4-E et permis nettoyés");
 const logout=await fetch("http://127.0.0.1:9999/logout?scope=local",{method:"POST",headers:{authorization:"Bearer "+token}});assert.ok(logout.ok);
 await assert.rejects(()=>operator(c=>finalize(c,p.plan_digest)));
 pass("08 session réelle révoquée: exécution refusée");
}finally{await pool.end();}
