import assert from "node:assert/strict";
import {createHmac,randomUUID} from "node:crypto";
import {execFileSync} from "node:child_process";
import pg from "pg";
import {createHandler} from "../../../server/lot5d/handler.mjs";
const origin="http://127.0.0.1:5173", auth="http://127.0.0.1:9999", rest="http://127.0.0.1:54321";

const sql=q=>execFileSync("psql",["-X","-qAt","-v","ON_ERROR_STOP=1","-c",q],{encoding:"utf8",timeout:15000}).trim();
assert.equal(sql("SELECT current_database()"),"schoolnet_lot5d_recovery_ci");
assert.equal(process.env.CI,"true");
assert.equal(process.env.SCHOOLNET_RECOVERY_BROWSER,"catalog-ci");
assert.equal(process.env.SCHOOLNET_RELEASE_RECIPE,"disposable-ci");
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
`);
const secret=process.env.BROWSER_JWT_SECRET;
assert.ok(secret?.length>=32);
const enc=v=>Buffer.from(JSON.stringify(v)).toString("base64url");
function token(role){const data=enc({alg:"HS256",typ:"JWT"})+"."+enc({role,exp:Math.floor(Date.now()/1000)+7200});return data+"."+createHmac("sha256",secret).update(data).digest("base64url");}
const anon=token("anon"), service=token("service_role");
async function login(a){
 const r=await fetch(auth+"/token?grant_type=password",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({email:a.email,password:pwd})});
 assert.equal(r.status,200);return (await r.json()).access_token;
}
const [at,st,lt]=await Promise.all([login(admin),login(student),login(schoolAdmin)]);
const bucket="student-enrollment-documents",storage="http://127.0.0.1:5000";
const path=source+"/fixture.pdf", otherPath=preserved+"/open.pdf";
const bytes=Buffer.from("%PDF-1.4\nSchoolnet isolated proof fixture\n%%EOF\n");
const altered=Buffer.from("%PDF-1.4\nOVERWRITE\n%%EOF\n");
const pass=s=>console.log("PASS "+s);
const call=(token,method,path,body,headers={})=>fetch(storage+path,{method,headers:{authorization:"Bearer "+token,apikey:anon,...headers},body});
const bucketR=await call(service,"POST","/bucket",JSON.stringify({id:bucket,name:bucket,public:false,file_size_limit:10485760}),{"content-type":"application/json"});
assert.ok(bucketR.ok,"bucket: "+bucketR.status+" "+await bucketR.text());
const upload=(t,p,content=bytes,upsert=false)=>call(t,"POST","/object/"+bucket+"/"+p,content,{"content-type":"application/pdf","x-upsert":String(upsert)});
const download=(t,p)=>call(t,"GET","/object/authenticated/"+bucket+"/"+p);
async function same(p,expected=bytes){
 const r=await download(at,p);assert.equal(r.status,200,"download "+p+" "+r.status);
 assert.deepEqual(Buffer.from(await r.arrayBuffer()),expected);
}
let r=await upload(at,path);assert.ok(r.ok,"upload "+r.status+" "+await r.text());
await same(path);
sql(`INSERT INTO public.student_enrollment_documents(enrollment_id,document_type,original_filename,storage_path,mime_type,size_bytes,uploaded_by) VALUES ('${source}','previous_report','fixture.pdf','${path}','application/pdf',${bytes.length},'${admin.uid}');`);
pass("Supabase Storage réel : dépôt admin et téléchargement binaire identique avant reprise");
for(const t of [st,lt,anon]){
 r=await download(t,path);assert.ok(!r.ok,"unauthorized read "+r.status);
 r=await upload(t,source+"/unauthorized.pdf");assert.ok(!r.ok,"unauthorized upload "+r.status);
}
pass("Élève, admin local et anonyme : téléchargement et dépôt refusés");
const pool=new pg.Pool({host:"127.0.0.1",port:5432,database:"schoolnet_lot5d_recovery_ci",user:"lot5d_recovery_gateway",password:"release_fixture_only",max:2,statement_timeout:8000});
const args={enabled:true,origin,authUrl:auth+"/user",anonKey:anon,pool};
const handler=createHandler(args), closed=createHandler({...args,enabled:false});
const requestBody={operation:id(),source,student:student.uid,sourceYear:old,sourceClass:originClass,targetYear:cur,decision:"re_enroll",targetClass,effectiveOn:baseDate};
const req=(t=at,b=requestBody,o=origin)=>new Request(origin+"/api/lot5d/recovery",{method:"POST",headers:{origin:o,authorization:"Bearer "+t,"content-type":"application/json"},body:JSON.stringify(b)});
const before=sql("SELECT count(*) FROM schoolnet_private.lot5d_recovery_receipts");
const managed=process.env.SCHOOLNET_MANAGED_RECIPE==="managed-ci";
try{
 if(managed){
   assert.equal(sql("SELECT schoolnet_private.lot5d_storage_guard_ready()"),"t");
   assert.equal(sql("SELECT NOT rolsuper AND rolbypassrls AND rolcreaterole FROM pg_roles WHERE rolname=current_user"),"t");
   assert.equal(sql("SELECT NOT has_schema_privilege('lot5d_recovery_gateway','public','USAGE') AND NOT has_schema_privilege('lot5d_recovery_owner','auth','USAGE') AND NOT has_table_privilege('lot5d_recovery_owner','auth.sessions','SELECT')"),"t");
   await assert.rejects(pool.query("SELECT public.is_admin()"),e=>e.code==="42501");
   pass("Rôles gérés distincts, aucun accès public du login et aucun accès direct Auth du propriétaire");
 }
 assert.equal((await closed(req())).status,404);
 assert.equal((await handler(req())).status,403);
 assert.equal(sql("SELECT count(*) FROM schoolnet_private.lot5d_recovery_receipts"),before);
 pass("Double verrou : HTTP désactivé et mandat absent sans écriture");
 assert.equal(sql("SELECT has_table_privilege('lot5d_recovery_gateway','public.student_enrollments','SELECT') OR has_table_privilege('lot5d_recovery_gateway','schoolnet_private.lot5d_release_mandate','SELECT') OR has_function_privilege('lot5d_recovery_gateway','schoolnet_private.recover_lot5d_from_session(uuid,uuid,bigint,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid,date)','EXECUTE')"),"f");
 sql(`INSERT INTO schoolnet_private.lot5d_release_mandate(source,actor,student,source_year,source_class,target_year,decision,target_class,effective_on,enabled,expires_at) VALUES ('${source}','${admin.uid}','${student.uid}','${old}','${originClass}','${cur}','re_enroll','${targetClass}','${baseDate}',false,now()+interval '1 hour')`);
 assert.equal((await handler(req())).status,403);
 sql("UPDATE schoolnet_private.lot5d_release_mandate SET enabled=true");
 assert.equal((await handler(req())).status,403);
 r=await upload(at,source+"/frozen.pdf");assert.ok(!r.ok,"frozen upload "+r.status);
 r=await call(at,"POST","/object/upload/sign/"+bucket+"/"+source+"/signed.pdf");assert.ok(!r.ok,"signed URL issued after freeze "+r.status);
 await same(path);
 if(managed){
   assert.throws(()=>sql("DELETE FROM public.student_enrollment_documents WHERE enrollment_id='"+source+"'"));
   pass("Le gel préalable protège aussi la référence documentaire en base");
 }
 pass("Gel avant confirmation : nouveau dépôt et nouvelle URL de dépôt signée refusés, mandat non drainé bloqué");
 // Only in the disposable fixture, model the operator's previously completed
 // drain; this does not simulate the actual duration nor assert a hosted drain.
 sql("UPDATE schoolnet_private.lot5d_release_mandate SET frozen_at=now()-interval '3 hours',drained_at=now()");
 for(const t of [st,lt])assert.equal((await handler(req(t))).status,403);
 assert.equal((await handler(req("bogus"))).status,401);
 assert.equal((await handler(req(at,requestBody,"https://other.example"))).status,403);
 assert.equal((await handler(req(at,{...requestBody,targetClass:otherClass}))).status,403);
 assert.equal((await handler(req(at,{...requestBody,effectiveOn:sql("SELECT current_date-1")}))).status,403);
 pass("Mandat exact, rôle, origine et date vérifiés ; rôle PostgreSQL sans accès direct");
 r=await handler(req());assert.equal(r.status,200,"gateway commit");
 const receipt=await r.json();assert.equal(receipt.closed,1);assert.equal(receipt.new_registrations,1);
 assert.equal(sql("SELECT status FROM public.student_enrollments WHERE id='"+source+"'"),"completed");
 r=await handler(req());assert.equal(r.status,200);assert.deepEqual(await r.json(),receipt);
 assert.equal((await handler(req(at,{...requestBody,operation:id()}))).status,409);
 pass("pg paramétré + GoTrue réel + mandat : confirmation, rejeu identique sans doublon");
 const meta=sql("SELECT to_jsonb(d) FROM public.student_enrollment_documents d WHERE enrollment_id='"+source+"'");
 await same(path);pass("Après clôture : le fichier historique reste téléchargeable à l'identique");
 r=await upload(at,source+"/new.pdf");assert.ok(!r.ok,"archived upload "+r.status);
 await same(path);pass("Nouveau fichier sur dossier clôturé refusé");
 r=await upload(at,path,altered,true);assert.ok(!r.ok,"archived upsert "+r.status);
 r=await call(at,"PUT","/object/"+bucket+"/"+path,altered,{"content-type":"application/pdf"});assert.ok(!r.ok,"archived PUT "+r.status);
 await same(path);pass("Remplacement et upsert refusés ; octets historiques inchangés");
 for(const t of [at,st,lt,anon]){
   r=await call(t,"DELETE","/object/"+bucket+"/"+path);
   await same(path);
   r=await call(t,"DELETE","/object/"+bucket,JSON.stringify({prefixes:[path]}),{"content-type":"application/json"});
   // The API may return [] with HTTP 200 for RLS-filtered deletions.
   if(r.ok){const deleted=await r.json();assert.ok(Array.isArray(deleted)&&deleted.length===0,"delete response listed a removed object");}
   await same(path);
 }
 pass("Suppression directe et groupée via Storage : aucun objet effacé pour quatre rôles");
 r=await call(at,"POST","/object/move",JSON.stringify({bucketId:bucket,sourceKey:path,destinationKey:preserved+"/moved.pdf"}),{"content-type":"application/json"});
 assert.ok(!r.ok,"move "+r.status);
 await same(path);pass("Déplacement d'un fichier historique refusé");
 r=await call(at,"POST","/object/upload/sign/"+bucket+"/"+preserved+"/signed.pdf");assert.ok(r.ok,"open signed URL "+r.status+" "+await r.text());
 r=await upload(at,otherPath);assert.ok(r.ok,"open upload "+r.status+" "+await r.text());await same(otherPath);
 r=await upload(at,otherPath,altered,true);assert.ok(!r.ok,"open upsert "+r.status);
 await same(otherPath);pass("Autre dossier ouvert : URL signée, nouveau dépôt et lecture autorisés, écrasement refusé");
 assert.equal(sql("SELECT to_jsonb(d) FROM public.student_enrollment_documents d WHERE enrollment_id='"+source+"'"),meta);
 assert.equal(sql("SELECT count(*) FROM storage.objects WHERE bucket_id='"+bucket+"'"),"2");
 assert.equal(sql("SELECT count(*) FROM schoolnet_private.lot5d_recovery_receipts"),"1");
 pass("Références historiques et deux objets intacts ; un seul reçu");
 sql("UPDATE schoolnet_private.lot5d_release_mandate SET enabled=false");
 assert.equal((await handler(req())).status,403);
 pass("Révocation du mandat : refus immédiat");
}finally{await pool.end();}
