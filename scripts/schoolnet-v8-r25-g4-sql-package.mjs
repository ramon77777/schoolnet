// R25 G4.1: deterministic text generation only. No DB or network client.
// Candidate is deliberately runnable only with an explicit isolated-test session marker.
// The marker is NOT an authentication boundary; the CI runner also enforces network none.
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {readFileSync} from "node:fs";
import {pathToFileURL} from "node:url";

export const manifestPath="docs/releases/SCHOOLNET_V8_R25G1_DELIVERY_MANIFEST_2026-12-15.json";
export const manifestBlob="62642a0eefde8d1eac5f00e808a267f88340225f";
const sha256=s=>createHash("sha256").update(s).digest("hex");
export const gitBlob=s=>{const b=Buffer.from(s,"utf8");return createHash("sha1").update("blob "+b.length+"\0").update(b).digest("hex");};
export const normalize=s=>s.replace(/\r\n/g,"\n");
const lit=s=>"'"+s.replaceAll("'","''")+"'";
const arr=xs=>"ARRAY["+xs.map(lit).join(",")+"]::text[]";
const sorted=xs=>[...new Set(xs)].sort();
const readDefault=p=>readFileSync(p,"utf8");
const names=(s,re)=>[...s.matchAll(re)].map(m=>m[1]);
const fixtureGuard="IF current_setting('schoolnet.r25_g4_fixture',true) IS DISTINCT FROM 'disconnected-qualification' THEN RAISE EXCEPTION 'R25_G4_ISOLATED_FIXTURE_ONLY'; END IF;";
const roles=arr(["anon","authenticated","service_role"]);

export function buildPackage(read=readDefault){
 const raw=normalize(read(manifestPath));
 assert.equal(gitBlob(raw),manifestBlob,"G4_MANIFEST_DRIFT");
 const m=JSON.parse(raw);
 assert.equal(m.qualifiedCommit,"b9e528ad9fcf42b3d0df7d4d2c24bf20e47ad99d");
 assert.equal(m.baselineMain,"5da98dd5c139f9bf31a7facd2e89b11705b0db65");
 assert.equal(m.sqlCandidates.length,36);
 const tables=[],functions=[],altered=[],triggerTargets=[],steps=[];
 for(const [i,p] of m.sqlCandidates.entries()){
  assert.equal(p.ciOrder,i+1);
  assert.match(p.path,/^supabase\/proposals\/r25[a-z0-9_]+_CANDIDATE_ONLY\.sql$/);
  const s=normalize(read(p.path));
  assert.equal(Buffer.byteLength(s),p.bytes,"G4_SIZE_DRIFT "+p.path);
  assert.equal(gitBlob(s),p.gitBlobSha,"G4_BLOB_DRIFT "+p.path);
  // Each pinned input has exactly one outer transaction. No other edits to its SQL.
  assert.equal((s.match(/^BEGIN;\s*$/gm)||[]).length,1,p.path);
  assert.equal((s.match(/^COMMIT;\s*$/gm)||[]).length,1,p.path);
  assert.match(s,/^(?:--[^\n]*\n|\s*\n)*BEGIN;\n/,p.path);
  assert.match(s,/\nCOMMIT;\s*$/,p.path);
  // Additional guard, not a general-purpose SQL parser; exact Git pins are mandatory.
  assert.doesNotMatch(s,/^\s*(?:GRANT|ALTER DEFAULT PRIVILEGES|ALTER TYPE|DROP (?:TABLE|SCHEMA|FUNCTION)|TRUNCATE|VACUUM|CREATE (?:UNIQUE )?INDEX CONCURRENTLY|START TRANSACTION|ROLLBACK\s*;|PREPARE TRANSACTION|COMMIT PREPARED|SET (?:LOCAL )?ROLE)\b/im,p.path);
  assert.doesNotMatch(s,/^\\/m,p.path);
  const created=names(s,/^CREATE FUNCTION ([a-z_][a-z_0-9]*\.[a-z_][a-z_0-9]*)\(/gm);
  const replaced=names(s,/^CREATE OR REPLACE FUNCTION ([a-z_][a-z_0-9]*\.[a-z_][a-z_0-9]*)\(/gm);
  for(const f of replaced)assert.ok(functions.includes(f),"G4_REPLACEMENT_NOT_PREVIOUSLY_CREATED "+f);
  functions.push(...created);
  tables.push(...names(s,/^CREATE TABLE ([a-z_][a-z_0-9]*\.[a-z_][a-z_0-9]*)\b/gm));
  altered.push(...names(s,/^ALTER TABLE ([a-z_][a-z_0-9]*\.[a-z_][a-z_0-9]*)\b/gm));
  triggerTargets.push(...names(s,/^CREATE (?:CONSTRAINT )?TRIGGER [a-z_0-9]+[\s\S]*?\bON ([a-z_][a-z_0-9]*\.[a-z_][a-z_0-9]*)\b/gm));
  const body=s.replace(/^BEGIN;$/m,"-- G4: outer BEGIN").replace(/^COMMIT;$/m,"-- G4: outer COMMIT");
  steps.push({order:i+1,group:p.group,path:p.path,gitBlobSha:p.gitBlobSha,bytes:p.bytes,sourceSha256:sha256(s),bodySha256:sha256(body),body});
 }
 assert.equal(new Set(tables).size,tables.length);
 assert.equal(tables.length,13);
 assert.equal(new Set(functions).size,functions.length);
 assert.equal(functions.length,160);
 assert.ok(tables.every(t=>t.startsWith("schoolnet_private.")));
 assert.ok(functions.every(f=>f.startsWith("schoolnet_private.r25_")||f.startsWith("public.schoolnet_bulletin_")));
 const legacy=sorted([...altered,...triggerTargets]).filter(t=>!tables.includes(t));
 assert.ok(legacy.length>0&&legacy.every(t=>t.startsWith("schoolnet_private.")));
 const preflight="DO $g4_preflight$\nDECLARE x text; BEGIN\n "+
  fixtureGuard+"\n"+
  " IF current_setting('server_version_num')::int/10000<>17 THEN RAISE EXCEPTION 'R25_G4_PG_MAJOR'; END IF;\n"+
  " IF NOT pg_try_advisory_xact_lock(hashtextextended('schoolnet-r25-g4-install',0)) THEN RAISE EXCEPTION 'R25_G4_BUSY'; END IF;\n"+
  " FOREACH x IN ARRAY "+roles+" LOOP IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=x) THEN RAISE EXCEPTION 'R25_G4_ROLE_MISSING'; END IF; END LOOP;\n"+
  " IF to_regnamespace('schoolnet_private') IS NULL THEN RAISE EXCEPTION 'R25_G4_SCHEMA_MISSING'; END IF;\n"+
  " FOREACH x IN ARRAY "+arr(tables)+" LOOP IF to_regclass(x) IS NOT NULL THEN RAISE EXCEPTION 'R25_G4_COLLISION %',x; END IF; END LOOP;\n"+
  " FOREACH x IN ARRAY "+arr(functions)+" LOOP IF EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname||'.'||p.proname=x) THEN RAISE EXCEPTION 'R25_G4_COLLISION %',x; END IF; END LOOP;\n"+
  " FOREACH x IN ARRAY "+arr(legacy)+" LOOP IF to_regclass(x) IS NULL THEN RAISE EXCEPTION 'R25_G4_LEGACY_RELATION_MISSING %',x; END IF; END LOOP;\n"+
  " END $g4_preflight$;\n";
 // Snapshot only original columns of affected historical relations, inside the
 // isolated transaction. Nothing nominative is returned or written to disk.
 const snapshot="LOCK TABLE "+legacy.join(", ")+" IN ACCESS EXCLUSIVE MODE NOWAIT;\n"+
  "CREATE TEMP TABLE r25_g4_legacy_before(relation text PRIMARY KEY, cols text NOT NULL, row_count bigint NOT NULL, row_digest text NOT NULL, acl text, rls boolean NOT NULL, force_rls boolean NOT NULL) ON COMMIT DROP;\n"+
  "DO $g4_capture$ DECLARE x text; cs text; nr bigint; dg text; BEGIN\n"+
  " FOREACH x IN ARRAY "+arr(legacy)+" LOOP\n"+
  " SELECT string_agg(quote_ident(attname),', ' ORDER BY attnum) INTO cs FROM pg_attribute WHERE attrelid=to_regclass(x) AND attnum>0 AND NOT attisdropped;\n"+
  " EXECUTE format('SELECT count(*), encode(sha256(convert_to(coalesce(string_agg(to_jsonb(t)::text, chr(10) ORDER BY to_jsonb(t)::text),''''),''UTF8'')),''hex'') FROM (SELECT %s FROM %s) t',cs,x::regclass) INTO nr,dg;\n"+
  " INSERT INTO pg_temp.r25_g4_legacy_before SELECT x,cs,nr,dg,relacl::text,relrowsecurity,relforcerowsecurity FROM pg_class WHERE oid=to_regclass(x);\n"+
  " END LOOP; END $g4_capture$;\n";
 const compareLegacy="DO $g4_preserve$ DECLARE b record; nr bigint; dg text; BEGIN\n"+
  " FOR b IN SELECT * FROM pg_temp.r25_g4_legacy_before LOOP\n"+
  " EXECUTE format('SELECT count(*), encode(sha256(convert_to(coalesce(string_agg(to_jsonb(t)::text, chr(10) ORDER BY to_jsonb(t)::text),''''),''UTF8'')),''hex'') FROM (SELECT %s FROM %s) t',b.cols,b.relation::regclass) INTO nr,dg;\n"+
  " IF nr<>b.row_count OR dg<>b.row_digest THEN RAISE EXCEPTION 'R25_G4_LEGACY_DATA_CHANGED %',b.relation; END IF;\n"+
  " IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid=to_regclass(b.relation) AND relacl::text IS NOT DISTINCT FROM b.acl AND relrowsecurity=b.rls AND relforcerowsecurity=b.force_rls) THEN RAISE EXCEPTION 'R25_G4_LEGACY_ACL_CHANGED %',b.relation; END IF;\n"+
  " END LOOP; END $g4_preserve$;\n";
 const postflight="DO $g4_postflight$ DECLARE x text; r text; f record; t record; used boolean; BEGIN\n"+
  " FOREACH x IN ARRAY "+arr(tables)+" LOOP\n"+
  " SELECT c.* INTO t FROM pg_class c WHERE c.oid=to_regclass(x) AND c.relkind='r';\n"+
  " IF NOT FOUND OR NOT t.relrowsecurity THEN RAISE EXCEPTION 'R25_G4_TABLE_RLS %',x; END IF;\n"+
  " IF EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid=t.oid AND NOT convalidated) THEN RAISE EXCEPTION 'R25_G4_UNVALIDATED_CONSTRAINT %',x; END IF;\n"+
  " FOREACH r IN ARRAY "+roles+" LOOP IF has_table_privilege(r,t.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(r,t.oid,'SELECT,INSERT,UPDATE,REFERENCES') THEN RAISE EXCEPTION 'R25_G4_TABLE_ACL % %',x,r; END IF; END LOOP;\n"+
  " IF EXISTS(SELECT 1 FROM aclexplode(coalesce(t.relacl,acldefault('r',t.relowner))) a WHERE a.grantee<>t.relowner) OR EXISTS(SELECT 1 FROM pg_attribute att CROSS JOIN LATERAL aclexplode(att.attacl) a WHERE att.attrelid=t.oid AND a.grantee<>t.relowner) THEN RAISE EXCEPTION 'R25_G4_UNEXPECTED_TABLE_GRANT %',x; END IF;\n"+
  " EXECUTE format('SELECT EXISTS(SELECT 1 FROM %s)',x::regclass) INTO used; IF used THEN RAISE EXCEPTION 'R25_G4_NONEMPTY_NEW_TABLE %',x; END IF;\n"+
  " END LOOP;\n"+
  " FOREACH x IN ARRAY "+arr(functions)+" LOOP\n"+
  " IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname||'.'||p.proname=x)<>1 THEN RAISE EXCEPTION 'R25_G4_FUNCTION_MISSING_OR_AMBIGUOUS %',x; END IF;\n"+
  " SELECT p.*,n.nspname INTO f FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname||'.'||p.proname=x;\n"+
  " FOREACH r IN ARRAY "+roles+" LOOP IF has_function_privilege(r,f.oid,'EXECUTE') THEN RAISE EXCEPTION 'R25_G4_FUNCTION_ACL % %',x,r; END IF; END LOOP;\n"+
  " IF EXISTS(SELECT 1 FROM aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) a WHERE a.grantee<>f.proowner AND a.privilege_type='EXECUTE') THEN RAISE EXCEPTION 'R25_G4_UNEXPECTED_EXECUTE %',x; END IF;\n"+
  " IF f.prosecdef AND (f.nspname='public' OR array_position(f.proconfig,'search_path=pg_catalog') IS NULL) THEN RAISE EXCEPTION 'R25_G4_DEFINER_FENCE %',x; END IF;\n"+
  " END LOOP; END $g4_postflight$;\n";
 const sql="-- SCHOOLNET R25 G4.1 CANDIDATE ONLY / ISOLATED TEST ONLY. NO HOSTED GO.\nBEGIN;\nSET LOCAL lock_timeout='2s';\nSET LOCAL statement_timeout='60s';\n"+
  preflight+snapshot+steps.map(s=>"\n-- G4 CHECKPOINT "+String(s.order).padStart(2,"0")+" / "+s.gitBlobSha+" / "+s.path+"\n"+s.body).join("\n")+"\n"+
  compareLegacy+postflight+"-- G4 FINAL CHECKPOINT: all assertions passed, one commit follows.\nCOMMIT;\n";
 const plan={format:"SCHOOLNET_R25_G4_SQL_CANDIDATE_V1",status:"ISOLATED_QUALIFICATION_ONLY_NO_HOSTED_GO",qualifiedCommit:m.qualifiedCommit,baselineMain:m.baselineMain,manifestBlob,sourceBytes:steps.reduce((s,p)=>s+p.bytes,0),transaction:"SINGLE_ATOMIC_CANDIDATE_WITH_36_INTERNAL_CHECKPOINTS",newTables:tables,newFunctions:functions,affectedLegacyRelations:legacy,steps:steps.map(({body,...p})=>p),installSha256:sha256(sql),activationIncluded:false,officialMigrationsChanged:false};
 return {plan,install:sql,verifyDormant:"BEGIN READ ONLY;\n"+postflight+"COMMIT;\n"};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 const mode=process.argv[2];
 assert.ok(["plan","install","verifyDormant"].includes(mode),"Select plan, install, or verifyDormant (text generation only)");
 const p=buildPackage();
 process.stdout.write(mode==="plan"?JSON.stringify(p.plan,null,2)+"\n":p[mode]);
}
