// Same isolated container as R2.5-B, after its complete dormant test.
import assert from "node:assert/strict";
import {spawnSync,spawn} from "node:child_process";
import {readFileSync} from "node:fs";
assert.equal(process.env.CI,"true");
const id=process.env.SCHOOLNET_R25_QA_CONTAINER;
assert.match(id??"",/^[a-f0-9]{64}$/);
const inspect=spawnSync("docker",["inspect","--format","{{.Config.Image}}|{{.HostConfig.NetworkMode}}",id],{encoding:"utf8",timeout:10000});
assert.equal(inspect.stdout.trim(),"postgres:17.6|none");
const args=["exec","-i",id,"psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose"];
function exec(sql,denial){const x=spawnSync("docker",args,{input:sql,encoding:"utf8",timeout:45000,maxBuffer:2_000_000});if(denial){assert.notEqual(x.status,0,sql);assert.match(x.stderr,denial);return;}assert.equal(x.status,0,x.stderr);return x.stdout.trim().split("\n").at(-1);}
const uid=(prefix,n)=>"'"+prefix+"0000000-0000-4000-8000-"+String(n).padStart(12,"0")+"'";
const school=n=>uid(1,n), person=n=>uid(2,n), session=n=>uid(3,n), dossier=n=>uid(6,n);
const claims=(n,s=n)=>"SELECT set_config('request.jwt.claims',jsonb_build_object('sub',"+person(n)+",'role','authenticated','session_id',"+session(s)+",'exp',extract(epoch from clock_timestamp()+interval '30 minutes')::bigint,'user_metadata',jsonb_build_object('role','admin'))::text,true);";
const owner=(n,query,s=n)=>"BEGIN; "+claims(n,s)+query+"; COMMIT;";
const actor=(n,query)=>"BEGIN; SET LOCAL ROLE authenticated; "+claims(n)+query+"; COMMIT;";
const bind=(s,c,v,a,p,cv=11)=>"SELECT schoolnet_private.r25_bind_case("+[school(s),dossier(c),cv,v,person(a),person(p),"'QA explicit roster'"].join(",")+")";
const check=(s,c,b,action)=>"SELECT schoolnet_private.r25_require_binding_actor("+[school(s),dossier(c),"'"+b+"'","'"+action+"'"].join(",")+")";
const cfg=(s,v,m)=>"SELECT schoolnet_private.r25_config_set("+school(s)+","+v+",'"+m+"','QA mode change')";
const table="schoolnet_private.school_bulletin_publication_bindings";
exec(readFileSync("tests/r25/binding-fixture.sql","utf8"));
const before=exec("SELECT md5(string_agg(case_id::text||action,',' ORDER BY action)) FROM schoolnet_private.school_bulletin_v2_publication_events");
exec(readFileSync("supabase/proposals/r25c1_publication_binding_CANDIDATE_ONLY.sql","utf8"));
const fn=["r25_actor_matrix(text,uuid,uuid,uuid,uuid)","r25_membership(uuid,uuid,uuid,timestamptz)","r25_binding_no_legacy(uuid)","r25_config_binding_fence()","r25_bind_case(uuid,uuid,integer,integer,uuid,uuid,text)","r25_require_binding_actor(uuid,uuid,uuid,text)"].map(f=>"schoolnet_private."+f);
assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN unnest(ARRAY["+fn.map(f=>"'"+f+"'").join(",")+"]) f WHERE has_function_privilege(r,to_regprocedure(f),'EXECUTE');"),"0");
assert.equal(exec("SELECT relrowsecurity FROM pg_class WHERE oid='"+table+"'::regclass"),"t");
assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r WHERE has_table_privilege(r,'"+table+"','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(r,'"+table+"','SELECT,INSERT,UPDATE,REFERENCES')"),"0");
exec(actor(1,bind(1,1,2,8,9)),/42501/);
exec(owner(2,bind(1,1,2,8,9)),/R25_CONFIG_DENIED/);
exec(owner(1,bind(1,1,1,8,9)),/R25_BINDING_CONFIG/);
exec(owner(1,bind(1,1,2,8,9,10)),/R25_BINDING_CASE/);
exec(owner(1,bind(1,1,2,2,2)),/R25_BINDING_SEPARATION/);
exec(owner(1,bind(1,1,2,8,8)),/R25_BINDING_SEPARATION/);
exec(owner(1,bind(1,1,2,6,9)),/R25_BINDING_SEPARATION/);
exec(owner(1,bind(1,1,2,3,9)),/R25_BINDING_MEMBERSHIP/);
exec(owner(1,bind(1,3,2,8,9)),/R25_BINDING_LEGACY_CASE/);
exec(owner(1,bind(1,4,2,8,9)),/R25_BINDING_APPROVAL/);
exec(owner(1,bind(2,1,1,8,9)),/R25_BINDING_CASE/);
const advanced=exec(owner(1,bind(1,1,2,8,9)));
assert.match(advanced,/^[a-f0-9-]{36}$/);
exec(owner(1,bind(1,1,2,8,9)),/R25_BINDING_EXISTS/);
for(const [n,a] of [[8,"authorize"],[8,"cancel"],[9,"request"],[2,"finalize"],[9,"withdraw"]])assert.equal(exec(owner(n,check(1,1,advanced,a))),advanced);
for(const [n,a] of [[2,"authorize"],[8,"finalize"],[9,"authorize"],[2,"withdraw"],[1,"finalize"],[3,"finalize"]])exec(owner(n,check(1,1,advanced,a)),/R25_BINDING_ACTOR|R25_CONFIG_DENIED/);
exec(owner(8,check(1,1,advanced,"invented")),/R25_BINDING_ACTOR/);
exec(owner(8,check(1,1,advanced,"authorize"),9),/S4G6B25_SESSION_DENIED/);
exec(owner(1,cfg(1,2,"simplified")),/R25_CONFIG_BOUND_CIRCUIT/);
assert.equal(JSON.parse(exec(owner(1,cfg(2,1,"simplified")))).version,2);
const simple=exec(owner(1,bind(2,2,2,3,3)));
for(const a of ["authorize","cancel","request","finalize","withdraw"])assert.equal(exec(owner(3,check(2,2,simple,a))),simple);
exec(owner(2,check(2,2,simple,"finalize")),/R25_CONFIG_DENIED/);
exec(owner(3,check(2,2,advanced,"finalize")),/R25_BINDING_ACTOR/);
exec(owner(1,cfg(2,2,"advanced")),/R25_CONFIG_BOUND_CIRCUIT/);
// Revocation and replacement must never silently transfer rights.
exec("UPDATE public.schoolnet_school_memberships SET revoked_at=clock_timestamp() WHERE user_id="+person(8)+";");
exec(owner(9,check(1,1,advanced,"request")),/R25_BINDING_MEMBERSHIP/);
exec("UPDATE public.schoolnet_school_memberships SET revoked_at=NULL,assigned_at=assigned_at+interval '1 second' WHERE user_id="+person(8)+";");
exec(owner(8,check(1,1,advanced,"authorize")),/R25_BINDING_MEMBERSHIP/);
exec("UPDATE schoolnet_private.school_bulletin_v2_cases SET row_version=12 WHERE id="+dossier(2)+";");
exec(owner(3,check(2,2,simple,"finalize")),/R25_BINDING_STALE/);
for(const s of ["UPDATE "+table+" SET case_version=99","DELETE FROM "+table,"TRUNCATE "+table])exec(s,/R25_CONFIG_IMMUTABLE/);
assert.equal(exec("SELECT count(*) FROM "+table),"2");
assert.equal(exec("SELECT md5(string_agg(case_id::text||action,',' ORDER BY action)) FROM schoolnet_private.school_bulletin_v2_publication_events"),before);
console.log("PASS C.1 actor matrix, scoped bindings, roles, stale case, revocation, historical isolation, mode fence and dormant ACLs");
// Real two-connection contention: the existing school row lock must refuse a
// simultaneous configuration write, with no partial version inserted.
const child=spawn("docker",args,{stdio:["pipe","pipe","pipe"]});
let err="";child.stderr.on("data",d=>err+=d);
try {
 await new Promise((resolve,reject)=>{const timer=setTimeout(()=>reject(Error("lock readiness timeout")),10000);child.stdout.on("data",d=>{if(d.toString().includes("QA_LOCK_READY")){clearTimeout(timer);resolve();}});child.on("error",e=>{clearTimeout(timer);reject(e);});child.stdin.write("BEGIN; SELECT id FROM public.schoolnet_schools WHERE id="+school(1)+" FOR UPDATE; SELECT 'QA_LOCK_READY';\n");});
 exec(owner(1,cfg(1,2,"simplified")),/55P03/);
}finally{child.stdin.end("ROLLBACK;\n");}
assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_publication_config_versions WHERE school_id="+school(1)),"2");
console.log("PASS C.1 competing connection cannot bypass shared school lock");
