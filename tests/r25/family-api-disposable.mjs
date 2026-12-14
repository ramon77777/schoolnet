// SQL privilege test; each activation is a transaction rolled back immediately.
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
const functions=["schoolnet_private.r25_family_api_list()","schoolnet_private.r25_family_api_proof(uuid,uuid)","public.schoolnet_bulletin_r25_family_list()","public.schoolnet_bulletin_r25_family_download_proof(uuid,uuid)"];
const list="SELECT public.schoolnet_bulletin_r25_family_list()";
// Install the original publication components before revised family access.
export function installRevisionFamilyAccess(exec){
 for(const path of ["supabase/proposals/r25d2a_operator_command_CANDIDATE_ONLY.sql","supabase/proposals/r25f2c2c3a_revision_publication_controls_CANDIDATE_ONLY.sql","supabase/proposals/r25f2c2c3b_revision_operator_controls_CANDIDATE_ONLY.sql","supabase/proposals/r25f2c2c3b_revision_family_access_CANDIDATE_ONLY.sql"])exec(readFileSync(path,"utf8"));
}
export function installFamilyAPI(exec){
 exec(readFileSync("supabase/proposals/r25c3b1_family_api_CANDIDATE_ONLY.sql","utf8"));
 assertDormant(exec);
 assert.equal(exec("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname IN ('schoolnet_bulletin_r25_family_list','schoolnet_bulletin_r25_family_download_proof') AND p.prosecdef"),"0");
 assert.equal(exec("SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='schoolnet_private' AND p.proname IN ('r25_family_api_list','r25_family_api_proof') AND p.prosecdef AND 'search_path=pg_catalog'=ANY(p.proconfig)"),"2");
}
function assertDormant(exec){
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN unnest(ARRAY["+functions.map(f=>"'"+f+"'").join(",")+"]) f WHERE has_function_privilege(r,to_regprocedure(f),'EXECUTE')"),"0");
}
function activated(x,n,query,role="authenticated",denial){
 const grants="GRANT USAGE ON SCHEMA schoolnet_private TO authenticated; "+functions.map(f=>"GRANT EXECUTE ON FUNCTION "+f+" TO authenticated;").join(" ");
 const sql="BEGIN; "+grants+" SET LOCAL ROLE "+role+"; "+x.claims(n)+query+"; RESET ROLE; ROLLBACK;";
 return x.exec(sql,denial);
}
export function apiBefore(x){
 const {exec,asRole}=x;
 exec(asRole(5,list),/42501/);
 for(const n of [5,9,62])assert.deepEqual(JSON.parse(activated(x,n,list)),[]);
 activated(x,7,list,"authenticated",/R25_FAMILY_UNAVAILABLE/);
 for(const role of ["anon","service_role"])activated(x,5,list,role,/42501/);
 activated(x,5,"SELECT schoolnet_private.r25_family_list()","authenticated",/42501/);
 activated(x,5,"SELECT count(*) FROM schoolnet_private.school_bulletin_r25_family_grants","authenticated",/42501/);
 assertDormant(exec);
}
export function apiPublished(x,published,proof){
 const query="SELECT public.schoolnet_bulletin_r25_family_download_proof("+x.cid+","+x.lit(published.eventId)+")";
 for(const n of [5,9]){
  assert.deepEqual(JSON.parse(activated(x,n,list)),x.get(n));
  assert.deepEqual(JSON.parse(activated(x,n,query)),proof);
 }
 activated(x,62,query,"authenticated",/R25_FAMILY_UNAVAILABLE/);
 activated(x,7,query,"authenticated",/R25_FAMILY_UNAVAILABLE/);
 activated(x,9,"SELECT public.schoolnet_bulletin_r25_family_download_proof("+x.q(99)+","+x.lit(published.eventId)+")","authenticated",/R25_FAMILY_UNAVAILABLE/);
 assertDormant(x.exec);
}
export function apiRevoked(x,published){
 assert.deepEqual(JSON.parse(activated(x,9,list)),[]);
 activated(x,9,"SELECT public.schoolnet_bulletin_r25_family_download_proof("+x.cid+","+x.lit(published.eventId)+")","authenticated",/R25_FAMILY_UNAVAILABLE/);
 assert.equal(JSON.parse(activated(x,5,list)).length,1);
 assertDormant(x.exec);
}
export function apiWithdrawn(x){
 for(const n of [5,9,62])assert.deepEqual(JSON.parse(activated(x,n,list)),[]);
 activated(x,5,"SELECT public.schoolnet_bulletin_r25_family_download_proof("+x.cid+","+x.lit(x.published.eventId)+")","authenticated",/R25_FAMILY_UNAVAILABLE/);
 assertDormant(x.exec);
 console.log("PASS R25 FAMILY API: exact four-function temporary authenticated ACL, real row checks, public invoker/private definer, denied direct tables and kernels, pre/after-publication, revocation and withdrawal, default closed.");
}
