// Auth HTTP real (GoTrue) + PostgreSQL 17 + private HTTP gateway.
// All users and school data are disposable fixtures.
import {test} from "node:test";
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";
import {execFileSync} from "node:child_process";
import {startRecoveryGateway,validRequest} from "../release-candidates/lot5d-year-recovery/gateway/server.mjs";
import {allowLocalRecovery,createRecoverySubmit} from "../src/features/enrollments/lib/schoolYearRecoveryTransport.ts";
const origin="http://127.0.0.1:5173";
const base="http://127.0.0.1:9999";
const endpoint="http://127.0.0.1:8787/api/lot5d/recovery";
const student="11111111-1111-4111-8111-111111111111";
const previous="20252025-2025-4025-8025-202520252025",target="20262026-2026-4026-8026-202620262026";
const from="c0250000-0000-4000-8000-000000000025",fifth="c0270000-0000-4000-8000-000000000027";
const another="c0260000-0000-4000-8000-000000000026";
const pwd="Schoolnet-local-fixture-2026!only";
const sql=q=>execFileSync("psql",["-X","-qAt","-v","ON_ERROR_STOP=1","-c",q],
 {encoding:"utf8",timeout:10000}).trim();
const snapshot=()=>sql("SELECT jsonb_build_array((SELECT jsonb_agg(to_jsonb(e) ORDER BY id) FROM public.student_enrollments e),"+
 "(SELECT jsonb_agg(to_jsonb(c) ORDER BY class_id,student_id) FROM public.class_students c),"+
 "(SELECT jsonb_agg(to_jsonb(e) ORDER BY id) FROM public.student_enrollment_events e),"+
 "(SELECT jsonb_agg(to_jsonb(y) ORDER BY id) FROM public.school_years y),"+
 "(SELECT jsonb_agg(to_jsonb(r) ORDER BY operation_id) FROM schoolnet_private.lot5d_recovery_receipts r))");
async function auth(path,method,body,token){
 const r=await fetch(base+path,{method,headers:{"Content-Type":"application/json",...(token?{authorization:"Bearer "+token}:{})},
  ...(body?{body:JSON.stringify(body)}:{}),signal:AbortSignal.timeout(10000)});
 assert.ok(r.ok,"Auth HTTP "+r.status+" "+path);
 return r.status===204?null:await r.json().catch(()=>null);
}
async function account(role){
 const email="recovery-"+randomUUID()+"@example.com";
 // Forged admin metadata must never convey admin access.
 await auth("/signup","POST",{email,password:pwd,data:{role:"admin"}});
 const {access_token:token,user}=await auth("/token?grant_type=password","POST",{email,password:pwd});
 assert.match(user.id,/^[0-9a-f-]{36}$/);
 assert.equal(user.user_metadata.role,"admin");
 assert.ok(token);
 sql("INSERT INTO public.profiles(id,role,full_name) VALUES('"+user.id+"','"+role+"','Compte de recette')");
 return {id:user.id,token,email};
}
async function request(token,body,opts={}){
 const response=await fetch(endpoint,{method:opts.method??"POST",headers:{origin:opts.origin??origin,
  "Content-Type":opts.media??"application/json",...(token?{authorization:"Bearer "+token}:{})},
  ...(opts.method==="GET"?{}:{body:typeof body==="string"?body:JSON.stringify(body)}),signal:AbortSignal.timeout(18000)});
 assert.equal(response.headers.get("cache-control"),"no-store");
 return {status:response.status,body:await response.json()};
}
test("Réinscription isolée avec vraie authentification Supabase Auth",async t=>{
 const server=await startRecoveryGateway();
 t.after(()=>new Promise(resolve=>server.close(resolve)));
 assert.equal(sql("SELECT current_database()"),"schoolnet_lot5d_recovery_ci");
 assert.equal((await fetch(base+"/health")).ok,true);
 const admin=await account("admin"),local=await account("school_admin"),learner=await account("student"),parent=await account("parent");
 const revoked=await account("admin");
 const downgraded=await account("admin");
 const p={operation:randomUUID(),source:sql("SELECT id FROM public.student_enrollments WHERE student_id='"+student+"' AND school_year_id='"+previous+"'"),
  student,sourceYear:previous,sourceClass:from,targetYear:target,decision:"re_enroll",targetClass:fifth,effectiveOn:sql("SELECT current_date")};
 assert.equal(validRequest(p),true);
 const initial=snapshot();
 const rejected=async(label,token,body,status,opts)=>t.test(label,async()=>{
  const result=await request(token,body,opts);
  assert.equal(result.status,status);assert.deepEqual(Object.keys(result.body),["error"]);
  assert.equal(snapshot(),initial);
 });
 await rejected("A01 — Sans jeton",null,p,401);
 await rejected("A02 — Jeton malformé","bad",p,401);
 const parts=admin.token.split(".");
 const changed=parts[2][0]==="A"?"B":"A";
 await rejected("A03 — Signature falsifiée",parts[0]+"."+parts[1]+"."+changed+parts[2].slice(1),p,401);
 await rejected("A04 — Responsable local malgré metadata admin",local.token,p,403);
 await rejected("A05 — Élève malgré metadata admin",learner.token,p,403);
 await rejected("A06 — Parent malgré metadata admin",parent.token,p,403);
 await rejected("A07 — Origine étrangère",admin.token,p,403,{origin:"https://example.com"});
 await rejected("A08 — GET interdit",admin.token,p,405,{method:"GET"});
 await rejected("A09 — Type de contenu interdit",admin.token,p,415,{media:"text/plain"});
 await rejected("A10 — Identité d'acteur fournie par navigateur",admin.token,{...p,actor:admin.id},422);
 await rejected("A11 — JSON invalide",admin.token,"{",422);
 await rejected("A12 — Taille excessive",admin.token,"a".repeat(5000),413);
 await rejected("A13 — Date impossible",admin.token,{...p,effectiveOn:"2026-02-30"},422);
 await rejected("A14 — Classe du même niveau",admin.token,{...p,targetClass:another},422);
 await rejected("A15 — Source obsolète",admin.token,{...p,sourceClass:another},422);
 await auth("/logout","POST",null,revoked.token);
 await rejected("A16 — Ancienne session après déconnexion",revoked.token,p,401);
 sql("UPDATE public.profiles SET role='teacher' WHERE id='"+downgraded.id+"'");
 await rejected("A17 — Autorisation retirée pendant la session",downgraded.token,p,403);
 const session=JSON.parse(Buffer.from(admin.token.split(".")[1],"base64url")).session_id;
 await t.test("A18 — Session authentique liée à l'identité et vérifiée en base",()=>{
  assert.equal(sql("SELECT count(*) FROM auth.sessions WHERE id='"+session+"' AND user_id='"+admin.id+"'"),"1");
  const sig="schoolnet_private.recover_lot5d_from_session(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date)";
  for(const role of ["anon","authenticated","service_role"])
   assert.equal(sql("SELECT has_function_privilege('"+role+"','"+sig+"','EXECUTE')"),"f");
 });
 let receipt;
 await t.test("A19 — Transport utilisé par l’interface: requête réelle et réponse vérifiée",async()=>{
  const send=createRecoverySubmit(async()=>admin.token,
    ()=>allowLocalRecovery(true,origin,"http://127.0.0.1:54321","isolated-ci"),
    (path,init)=>{
      assert.equal(path,"/api/lot5d/recovery");
      return fetch(endpoint,{...init,headers:{...init.headers,origin}});
    });
  const [first,second]=await Promise.all([send(p),send(p)]);
  assert.deepEqual(first,second);assert.equal(first.new_registrations,1);receipt=first;
 });
 await t.test("A20 — Inscription, historique et autre élève conservés",()=>{
  assert.equal(sql("SELECT count(*) FROM public.student_enrollments WHERE id='"+p.source+"' AND status='completed'"),"1");
  assert.equal(sql("SELECT count(*) FROM public.student_enrollments WHERE id='"+receipt.target_enrollment+"' AND class_id='"+fifth+"' AND created_by='"+admin.id+"' AND status='active'"),"1");
  assert.equal(sql("SELECT count(*) FROM public.student_enrollments WHERE status='active' AND school_year_id='"+target+"'"),"2");
  assert.equal(sql("SELECT count(*) FROM public.class_students WHERE student_id='"+student+"'"),"2");
  assert.equal(sql("SELECT count(*) FROM schoolnet_private.lot5d_recovery_receipts"),"1");
  assert.equal(sql("SELECT count(*) FROM public.school_years WHERE is_current AND id='"+target+"'"),"1");
 });
 await t.test("A21 — Rejeu divergent et second identifiant refusés",async()=>{
  const state=snapshot();
  assert.equal((await request(admin.token,{...p,targetClass:another})).status,409);
  assert.equal((await request(admin.token,{...p,operation:randomUUID()})).status,409);
  assert.equal(snapshot(),state);
 });
});
