// Candidate release package. Generates SQL text only. Never connects to a database.
// Five reviewed Git blobs are pinned. No secrets, migrations, deployments or grants
// to people. Installation is dormant; activation and suspension are separate SQL.
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {readFileSync} from "node:fs";
import {pathToFileURL} from "node:url";

export const sources = [
 ["s4g6c2a_publication_authorization","7ed1f157d48e11ddd37baf02f3c1320f904ebbec"],
 ["s4g6c2b_publication_final_check","d540ad2a18259a88c91a9f7c525b479a63b52165"],
 ["s4g6c3a_specimen_publication","808354243428347ae4b663a2e570f0b5b7928133"],
 ["s4g6c3b_family_download","3a6391b3706b23060b3666d78a39af3db7d54de3"],
 ["s4g6c3c_publication_api","94ae55dec416e2592eb07f4fbddc2ebf1848d7ea"]
];
const roles=["anon","authenticated","service_role"];
const schemas=["schoolnet_private","schoolnet_pdf_worker_private"];
const deps=[
 "auth.sessions","auth.users","public.classes","public.parent_links","public.profiles",
 "public.schoolnet_school_memberships","public.schoolnet_schools","public.schoolnet_student_no_email_requests",
 "storage.buckets","storage.objects",
 ...["school_bulletin_v2_cases","school_bulletin_v2_events","school_bulletin_v2_pdf_artifacts",
 "school_bulletin_v2_pilot_visas","school_bulletin_v2_policy_versions","school_bulletin_v2_snapshots",
 "school_class_principal_mandates","school_grading_periods"].map(x=>"schoolnet_private."+x)
];
const helpers=["s4d3k_immutable()","s4g1_principal_effective(uuid)","s4g4_student_current(uuid,uuid,uuid,uuid)",
 "s4g4b_has_grant(uuid,uuid,text)","s4g6a_scope(uuid,uuid,uuid,uuid)","s4g6b_object_fingerprint(text,integer)",
 "s4g6b25_approved_source(uuid)","s4g6b25_lock_sources()","s4g6b25_session(boolean)"].map(x=>"schoolnet_private."+x);
const ident="[a-z_][a-z0-9_]*\\.[a-z_][a-z0-9_]*";
const sig=ident+"\\([a-z, ]*\\)";
const literal=s=>"'"+s.replaceAll("'","''")+"'";
const arr=a=>"ARRAY["+a.map(literal).join(",")+"]::text[]";
const transaction=body=>"-- CANDIDATE ONLY. Requires separate owner GO before execution.\nBEGIN;\nSET LOCAL lock_timeout='5s';\nSET LOCAL statement_timeout='90s';\nDO $package_lock$ BEGIN IF NOT pg_try_advisory_xact_lock(hashtextextended('schoolnet-s4g6c-release',0)) THEN RAISE EXCEPTION 'S4G6C_PACKAGE_BUSY'; END IF; END $package_lock$;\n"+body+"\nCOMMIT;\n";
export function loadCandidates(read=path=>readFileSync(path,"utf8")) {
 return sources.map(([name,sha])=>{
  const path="supabase/proposals/"+name+"_CANDIDATE_ONLY.sql";
  // Git blobs use LF. Windows checkout CRLF is normalized solely for verification.
  const content=read(path).replace(/\r\n/g,"\n");
  const bytes=Buffer.from(content,"utf8");
  const digest=createHash("sha1").update("blob "+bytes.length+"\0").update(bytes).digest("hex");
  assert.equal(digest,sha,"Unreviewed SQL: "+path);
  assert.equal((content.match(/^BEGIN;$/gm)||[]).length,1);
  assert.equal((content.match(/^COMMIT;$/gm)||[]).length,1);
  assert.match(content,/^COMMIT;\s*$/m);
  assert.doesNotMatch(content,/^\s*(DROP|TRUNCATE|CREATE OR REPLACE|ALTER DEFAULT PRIVILEGES|SET ROLE)\b/im);
  return content.replace(/^BEGIN;$/m,"-- outer transaction").replace(/^COMMIT;$/m,"-- outer commit");
 });
}
export function buildPackage(read) {
 const bodies=loadCandidates(read),body=bodies.join("\n");
 const tables=[...body.matchAll(new RegExp("^CREATE TABLE ("+ident+")\\s*\\(","gm"))].map(m=>m[1]);
 const functions=[...body.matchAll(new RegExp("^REVOKE ALL ON FUNCTION ("+sig+") FROM PUBLIC,anon,authenticated,service_role;","gm"))].map(m=>m[1]);
 const created=[...body.matchAll(new RegExp("^CREATE FUNCTION ("+ident+")\\(","gm"))].map(m=>m[1]);
 const grants=[...body.matchAll(new RegExp("^GRANT EXECUTE ON FUNCTION ("+sig+") TO (authenticated|service_role);","gm"))].map(m=>[m[1],m[2]]);
 assert.equal(tables.length,7);
 assert.equal(functions.length,28);
 assert.equal(created.length,28);
 assert.equal(new Set(functions).size,28);
 assert.deepEqual(created.slice().sort(),functions.map(f=>f.split("(")[0]).sort());
 assert.equal(functions.filter(f=>f.startsWith("public.")).length,9);
 assert.equal(grants.length,18);
 assert.equal(grants.filter(g=>g[1]==="service_role").length,2);
 assert.equal(new Set(grants.map(g=>g[0])).size,18);
 assert.ok(grants.every(g=>functions.includes(g[0])));
 assert.ok(grants.every(([f,r])=>r==="service_role"?/^(schoolnet_pdf_worker_private\.s4g6c_issue_file_receipt|public\.schoolnet_bulletin_v2_pilot_publication_file_receipt)\(/.test(f):!f.startsWith("schoolnet_pdf_worker_private.")));
 const names=functions.map(f=>f.split("(")[0]);
 const preflight="DO $preflight$\nDECLARE x text; BEGIN\n"+
 " IF current_setting('server_version_num')::int / 10000 <> 17 THEN RAISE EXCEPTION 'S4G6C_UNREVIEWED_PG_VERSION'; END IF;\n"+
 " FOREACH x IN ARRAY "+arr(schemas)+" LOOP IF to_regnamespace(x) IS NULL THEN RAISE EXCEPTION 'S4G6C_MISSING_SCHEMA %',x; END IF; END LOOP;\n"+
 " FOREACH x IN ARRAY "+arr(deps)+" LOOP IF to_regclass(x) IS NULL THEN RAISE EXCEPTION 'S4G6C_MISSING_RELATION %',x; END IF; END LOOP;\n"+
 " FOREACH x IN ARRAY "+arr(helpers)+" LOOP IF to_regprocedure(x) IS NULL OR has_function_privilege('anon',to_regprocedure(x),'EXECUTE') OR has_function_privilege('authenticated',to_regprocedure(x),'EXECUTE') THEN RAISE EXCEPTION 'S4G6C_HELPER_MISMATCH %',x; END IF; END LOOP;\n"+
 " IF has_schema_privilege('anon','schoolnet_private','USAGE') OR NOT has_schema_privilege('authenticated','schoolnet_private','USAGE') OR has_schema_privilege('service_role','schoolnet_private','USAGE') OR has_schema_privilege('anon','schoolnet_pdf_worker_private','USAGE') OR has_schema_privilege('authenticated','schoolnet_pdf_worker_private','USAGE') OR NOT has_schema_privilege('service_role','schoolnet_pdf_worker_private','USAGE') THEN RAISE EXCEPTION 'S4G6C_SCHEMA_ACL'; END IF;\n"+
 " FOREACH x IN ARRAY "+arr(tables)+" LOOP IF to_regclass(x) IS NOT NULL THEN RAISE EXCEPTION 'S4G6C_RELATION_COLLISION %',x; END IF; END LOOP;\n"+
 " FOREACH x IN ARRAY "+arr(names)+" LOOP IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname||'.'||p.proname=x) THEN RAISE EXCEPTION 'S4G6C_FUNCTION_COLLISION %',x; END IF; END LOOP;\n"+
 " END $preflight$;\n";
 function verify(active) {
  const expected=active?grants:[];
  const checks=functions.map(f=>{
   const r=expected.find(g=>g[0]===f)?.[1];
   return " IF to_regprocedure("+literal(f)+") IS NULL THEN RAISE EXCEPTION 'S4G6C_MISSING_FUNCTION'; END IF;\n"+
    roles.map(role=>" IF has_function_privilege("+literal(role)+","+literal(f)+",'EXECUTE') IS DISTINCT FROM "+(role===r?"true":"false")+" THEN RAISE EXCEPTION 'S4G6C_FUNCTION_ACL "+f+" "+role+"'; END IF;\n").join("")+
    " IF EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE p.oid=to_regprocedure("+literal(f)+") AND a.grantee<>p.proowner"+(r?" AND a.grantee<>(SELECT oid FROM pg_roles WHERE rolname="+literal(r)+")":"")+" AND a.privilege_type='EXECUTE') THEN RAISE EXCEPTION 'S4G6C_UNEXPECTED_FUNCTION_GRANT'; END IF;\n";
  }).join("");
  return "DO $postflight$\nDECLARE x text; r text; BEGIN\n"+
   " FOREACH x IN ARRAY "+arr(tables)+" LOOP\n"+
   " IF NOT EXISTS(SELECT 1 FROM pg_class c WHERE c.oid=to_regclass(x) AND c.relkind='r' AND c.relrowsecurity) THEN RAISE EXCEPTION 'S4G6C_TABLE_RLS %',x; END IF;\n"+
   " FOREACH r IN ARRAY "+arr(roles)+" LOOP IF has_table_privilege(r,x,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') THEN RAISE EXCEPTION 'S4G6C_TABLE_ACL % %',x,r; END IF; END LOOP;\n"+
   " IF EXISTS(SELECT 1 FROM pg_class c CROSS JOIN LATERAL aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) a WHERE c.oid=to_regclass(x) AND a.grantee<>c.relowner) THEN RAISE EXCEPTION 'S4G6C_UNEXPECTED_TABLE_GRANT'; END IF;\n"+
   " END LOOP;\n"+checks+
   " IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND n.nspname||'.'||p.proname=ANY("+arr(names)+") AND p.prosecdef) THEN RAISE EXCEPTION 'S4G6C_PUBLIC_DEFINER'; END IF;\n"+
   " END $postflight$;\n";
 }
 const close=functions.map(f=>"REVOKE ALL ON FUNCTION "+f+" FROM PUBLIC,anon,authenticated,service_role;").join("\n");
 const open=grants.map(([f,r])=>"GRANT EXECUTE ON FUNCTION "+f+" TO "+r+";").join("\n");
 // Trigger dependencies must be removed before functions returning table row types.
 const triggers=[...body.matchAll(/^CREATE TRIGGER ([a-z_0-9]+) [^\n]*? ON ([a-z_0-9]+\.[a-z_0-9]+)\b/gm)].map(m=>[m[1],m[2]]);
 assert.equal(triggers.length,7);
 assert.ok(triggers.every(([,table])=>tables.includes(table)));
 // Not a data recovery/restore. Only an empty, never-used dormant package.
 // Locks prohibit inserts between the emptiness check and removal. RESTRICT
 // refuses external dependencies; transaction rollback restores any removed object.
 const removeEmpty="LOCK TABLE "+tables.join(",")+" IN ACCESS EXCLUSIVE MODE;\n"+
 verify(false)+
 "DO $empty$ DECLARE x text; used boolean; BEGIN\n"+
 " FOREACH x IN ARRAY "+arr(tables)+" LOOP\n"+
 " EXECUTE format('SELECT EXISTS(SELECT 1 FROM %s)',x::regclass) INTO used;\n"+
 " IF used THEN RAISE EXCEPTION 'S4G6C_NONEMPTY_NO_UNINSTALL'; END IF;\n"+
 " END LOOP; END $empty$;\n"+
 triggers.map(([name,table])=>"DROP TRIGGER "+name+" ON "+table+" RESTRICT;\n").join("")+
 "DROP FUNCTION "+functions.join(",")+" RESTRICT;\n"+
 "DROP TABLE "+tables.join(",")+" RESTRICT;\n"+
 preflight;

 return {tables,functions,grants,
  install:transaction(preflight+body+"\n"+close+"\n"+verify(false)),
  activate:transaction(verify(false)+open+"\n"+verify(true)),
  suspend:transaction(close+"\n"+verify(false)),
  uninstallEmpty:transaction(removeEmpty),
  verifyPreinstall:"BEGIN READ ONLY;\n"+preflight+"COMMIT;\n",
  verifyDormant:"BEGIN READ ONLY;\n"+verify(false)+"COMMIT;\n",
  verifyActive:"BEGIN READ ONLY;\n"+verify(true)+"COMMIT;\n"};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href) {
 const mode=process.argv[2];
 assert.ok(["install","activate","suspend","uninstallEmpty","verifyPreinstall","verifyDormant","verifyActive"].includes(mode),"Choose an explicit SQL output mode. No execution.");
 process.stdout.write(buildPackage()[mode]);
}
