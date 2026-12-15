// Disposable Supabase fixture ONLY. Never exports a runnable hosted inverse.
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {createHash} from "node:crypto";
import {exercise as qualifiedIntegration} from "../r25-g4/integrated-checks.mjs";
import {snapshotReadOnly,snapshotQuery,baseline} from "../../scripts/schoolnet-v8-r25-g5-hosted-review.mjs";
import {gitBlob,normalize} from "../../scripts/schoolnet-v8-r25-g4-sql-package.mjs";
assert.equal(process.env.CI,"true");assert.equal(process.env.GITHUB_ACTIONS,"true");
assert.ok(!process.env.SUPABASE_ACCESS_TOKEN&&!process.env.SUPABASE_DB_PASSWORD);
const lit=s=>"'"+String(s).replaceAll("'","''")+"'";
const ident=s=>{assert.match(s,/^[a-z_][a-z_0-9]*$/);return '"'+s+'"';};
const qual=s=>{assert.equal(s.split(".").length,2);return s.split(".").map(ident).join(".");};
const arr=xs=>"ARRAY["+xs.map(lit).join(",")+"]::text[]";
const key=x=>x.rel+"."+x.name;
const hash=s=>createHash("sha256").update(s).digest("hex");
const eq=(a,b)=>JSON.stringify(a)===JSON.stringify(b);
const sorted=xs=>[...xs].sort();
const sameKeys=(a,b)=>assert.deepEqual(sorted(a),sorted(b));
const queryRO=sql=>"BEGIN READ ONLY;\nSET LOCAL search_path=pg_catalog;\nSET LOCAL timezone='UTC';\n"+sql+";\nCOMMIT;\n";
function invQuery(relations,functions){
 const rels=arr(relations),fns=arr(functions);
 return "WITH rels AS (SELECT c.oid,n.nspname||'.'||c.relname AS rel FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname||'.'||c.relname=ANY("+rels+") AND c.relkind='r'),\n"+
  "cols AS (SELECT r.rel,a.attname AS name,a.attnum AS ordinal,format_type(a.atttypid,a.atttypmod) AS type,a.attnotnull AS notnull,pg_get_expr(d.adbin,d.adrelid) AS default_expr FROM rels r JOIN pg_attribute a ON a.attrelid=r.oid AND a.attnum>0 AND NOT a.attisdropped LEFT JOIN pg_attrdef d ON d.adrelid=r.oid AND d.adnum=a.attnum),\n"+
  "checks AS (SELECT r.rel,c.conname AS name,c.contype::text AS type,pg_get_constraintdef(c.oid) AS definition,c.convalidated AS validated,c.condeferrable AS deferrable,c.condeferred AS deferred FROM rels r JOIN pg_constraint c ON c.conrelid=r.oid),\n"+
  "trigs AS (SELECT r.rel,t.tgname AS name,pg_get_triggerdef(t.oid) AS definition,t.tgenabled::text AS enabled FROM rels r JOIN pg_trigger t ON t.tgrelid=r.oid AND NOT t.tgisinternal),\n"+
  "idx AS (SELECT r.rel,i.relname AS name,pg_get_indexdef(i.oid) AS definition,EXISTS(SELECT 1 FROM pg_constraint c WHERE c.conindid=i.oid) AS constraint_owned FROM rels r JOIN pg_index x ON x.indrelid=r.oid JOIN pg_class i ON i.oid=x.indexrelid),\n"+
  "f AS (SELECT n.nspname||'.'||p.proname AS name,pg_get_function_identity_arguments(p.oid) AS args FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname||'.'||p.proname=ANY("+fns+"))\n"+
  "SELECT jsonb_build_object('tables',coalesce((SELECT jsonb_agg(rel ORDER BY rel) FROM rels),'[]'),"+
  ["cols","checks","trigs","idx"].map(t=>lit(t)+",coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY rel,name) FROM "+t+" x),'[]')").join(",")+
  ",'functions',coalesce((SELECT jsonb_agg(to_jsonb(f) ORDER BY name,args) FROM f),'[]'))";
}
function delta(before,after){
 const b=new Map(before.map(x=>[key(x),x])),a=new Map(after.map(x=>[key(x),x]));
 return {removed:before.filter(x=>!a.has(key(x))),added:after.filter(x=>!b.has(key(x))),changed:before.filter(x=>a.has(key(x))&&!eq(x,a.get(key(x))))};
}
function dataQuery(cols,relations){
 const statements=relations.map(r=>{
  const names=cols.filter(c=>c.rel===r).sort((a,b)=>a.ordinal-b.ordinal).map(c=>ident(c.name));
  assert.ok(names.length,r);
  return "SELECT "+lit(r)+"::text AS relation,count(*) AS n,encode(sha256(convert_to(coalesce(string_agg(to_jsonb(t)::text,chr(10) ORDER BY to_jsonb(t)::text COLLATE \"C\"),''),'UTF8')),'hex') AS digest FROM (SELECT "+names.join(",")+" FROM "+qual(r)+") t";
 });
 return "SELECT jsonb_agg(to_jsonb(d) ORDER BY relation) FROM ("+statements.join(" UNION ALL ")+") d";
}
function guard(query,expected,code){
 assert.match(code,/^R25_[A-Z0-9_]+$/);
 return "DO $r25_recover_guard$ DECLARE actual jsonb; BEGIN SELECT * INTO actual FROM (\n"+query+"\n) q; IF actual IS DISTINCT FROM "+lit(JSON.stringify(expected))+"::jsonb THEN RAISE EXCEPTION '"+code+"'; END IF; END $r25_recover_guard$;\n";
}
export async function exercise(ctx){
 const {qa,exec,school,packageSql:p}=ctx;
 assert.equal(p.plan.installSha256,"b475b14f47a6e9ace1da89285294e630b4c7a8e5baaeb2b968db4270e2c0d665");
 const old=sorted(p.plan.affectedLegacyRelations),fresh=sorted(p.plan.newTables),fns=sorted(p.plan.newFunctions);
 assert.equal(old.length,17);assert.equal(fresh.length,13);assert.equal(fns.length,160);
 assert.ok(old.every(r=>!fresh.includes(r)));
 const relations=[...old,...fresh,"storage.buckets","storage.objects"];
 const capture=()=>JSON.parse(exec(queryRO(invQuery(relations,fns))));
 const snapshot=()=>JSON.parse(exec(snapshotReadOnly));
 const before=snapshot(),original=capture();
 assert.notEqual(before.catalog_sha256,baseline.catalog.catalog_sha256,"NO HOSTED TARGET");
 sameKeys(original.tables,[...old,"storage.buckets","storage.objects"]);
 assert.equal(original.functions.length,0);
 const historicQuery=dataQuery(original.cols,old);
 const rowsBefore=JSON.parse(exec(queryRO(historicQuery)));
 assert.ok(rowsBefore.some(r=>r.n>0),"historical fixture must be populated");
 await qualifiedIntegration(ctx); // actual install commits, all previous assertions still run
 const installed=snapshot(),current=capture();
 sameKeys(current.tables,relations);
 sameKeys(current.functions.map(x=>x.name),fns);
 assert.equal(installed.r25_routine_collisions,160);
 assert.notEqual(installed.catalog_sha256,before.catalog_sha256);
 assert.deepEqual(JSON.parse(exec(queryRO(historicQuery))),rowsBefore);
 const historical=x=>x.filter(y=>old.includes(y.rel));
 const d=Object.fromEntries(["cols","checks","trigs","idx"].map(k=>[k,delta(historical(original[k]),historical(current[k]))]));
 for(const x of Object.values(d))assert.equal(x.removed.length,0);
 for(const k of ["cols","trigs","idx"])assert.equal(d[k].changed.length,0,k);
 assert.equal(d.cols.added.length,10);assert.ok(d.cols.added.every(c=>c.name==="r25_scope_id"&&c.type==="uuid"&&!c.notnull&&c.default_expr===null));
 assert.equal(d.checks.changed.length,25);
 // Match exactly the historical CHECKs enumerated by the pinned source guards.
 const guardNames=[];
 for(const step of p.plan.steps){
  const src=normalize(readFileSync(step.path,"utf8"));assert.equal(gitBlob(src),step.gitBlobSha);
  for(const m of src.matchAll(/^ \('(school_[a-z_0-9]+)','([a-z_0-9]+)','CHECK /gm))guardNames.push("schoolnet_private."+m[1]+"."+m[2]);
 }
 assert.equal(guardNames.length,25);sameKeys(d.checks.changed.map(key),guardNames);
 assert.ok(d.checks.changed.every(c=>c.type==="c"&&c.validated&&!c.deferrable&&!c.deferred&&c.definition.startsWith("CHECK ")));
 console.log("R25_RECOVERY_DELTA "+JSON.stringify(Object.fromEntries(Object.entries(d).map(([kind,x])=>[kind,{added:x.added.map(y=>({relation:y.rel,name:y.name,type:y.type??null,definition:kind==="checks"?y.definition:undefined})),changed:x.changed.map(y=>({relation:y.rel,name:y.name,type:y.type??null}))}]))));
 // PostgreSQL records CREATE CONSTRAINT TRIGGER in pg_constraint (contype=t)
 // as well as pg_trigger. The single known deferred trigger must be dropped once.
 assert.equal(d.checks.added.length,13,JSON.stringify(d.checks.added));
 const constraintTriggers=d.checks.added.filter(c=>c.type==="t");
 assert.equal(constraintTriggers.length,1);
 const ct=constraintTriggers[0];
 assert.equal(ct.rel,"schoolnet_private.school_bulletin_v2_cases");
 assert.equal(ct.name,"r25_revision_transition_complete");
 assert.equal(ct.deferrable,true);assert.equal(ct.deferred,true);
 assert.ok(d.trigs.added.some(t=>key(t)===key(ct)&&t.definition.startsWith("CREATE CONSTRAINT TRIGGER ")));
 const addedTableConstraints=d.checks.added.filter(c=>c.type!=="t");
 assert.equal(addedTableConstraints.length,12);
 sameKeys(addedTableConstraints.filter(c=>c.type==="f").map(c=>c.rel),d.cols.added.map(c=>c.rel));

 assert.equal(d.checks.added.filter(c=>c.type==="f"&&c.definition.startsWith("FOREIGN KEY (r25_scope_id)")).length,10);
 sameKeys(d.checks.added.filter(c=>c.type==="c").map(c=>c.name),["r25_case_no_legacy_authorizer","r25_policy_required_fields"]);
 assert.equal(d.trigs.added.length,18);assert.ok(d.trigs.added.every(t=>t.name.startsWith("r25_")));
 assert.equal(d.idx.added.length,7);assert.ok(d.idx.added.every(i=>i.name.startsWith("r25_scope_")&&!i.constraint_owned));
 const newTriggers=current.trigs.filter(t=>fresh.includes(t.rel));
 assert.ok(newTriggers.every(t=>t.name.startsWith("r25_")));
 const storageAndHistorical=dataQuery(original.cols,[...old,"storage.buckets","storage.objects"]);
 const preserved=JSON.parse(exec(queryRO(storageAndHistorical)));
 const dormant=p.verifyDormant.replace(/^BEGIN READ ONLY;\n/,"").replace(/COMMIT;\n$/,"");
 assert.ok(dormant.startsWith("DO $g4_postflight$"));assert.doesNotMatch(dormant,/^COMMIT;$/m);
 const markers=d.cols.added.map(c=>"IF EXISTS(SELECT 1 FROM "+qual(c.rel)+" WHERE "+ident(c.name)+" IS NOT NULL) THEN RAISE EXCEPTION 'R25_RECOVERY_ACTIVITY'; END IF;").join("\n");
 const triggers=[...d.trigs.added,...newTriggers].map(t=>"DROP TRIGGER "+ident(t.name)+" ON "+qual(t.rel)+" RESTRICT;").join("\n");
 const dropChecks=[...addedTableConstraints,...d.checks.changed].map(c=>"ALTER TABLE "+qual(c.rel)+" DROP CONSTRAINT "+ident(c.name)+" RESTRICT;").join("\n");
 const dropIndexes=d.idx.added.map(i=>"DROP INDEX "+ident(i.rel.split(".")[0])+"."+ident(i.name)+" RESTRICT;").join("\n");
 const dropCols=d.cols.added.map(c=>"ALTER TABLE "+qual(c.rel)+" DROP COLUMN "+ident(c.name)+" RESTRICT;").join("\n");
 const restoreChecks=d.checks.changed.map(c=>"ALTER TABLE "+qual(c.rel)+" ADD CONSTRAINT "+ident(c.name)+" "+c.definition+";").join("\n");
 const dropFunctions="DROP FUNCTION "+current.functions.map(f=>qual(f.name)+"("+f.args+")").join(",\n")+" RESTRICT;\n";
 const dropNewTables="DROP TABLE "+fresh.map(qual).join(",\n")+" RESTRICT;\n";
 const gate="DO $r25_recover_fixture$ BEGIN IF current_setting('schoolnet.r25_recovery_fixture',true) IS DISTINCT FROM 'isolated-postcommit-recovery' THEN RAISE EXCEPTION 'R25_RECOVERY_FIXTURE_ONLY'; END IF; IF NOT pg_try_advisory_xact_lock(hashtextextended('schoolnet-r25-g4-install',0)) THEN RAISE EXCEPTION 'R25_RECOVERY_BUSY'; END IF; END $r25_recover_fixture$;\n";
 const marker="SET LOCAL schoolnet.r25_recovery_fixture='isolated-postcommit-recovery';\n";
 const body="SET LOCAL search_path=pg_catalog;\nSET LOCAL timezone='UTC';\nSET LOCAL lock_timeout='2s';\nSET LOCAL statement_timeout='60s';\n"+gate+
  "LOCK TABLE "+sorted(relations).map(qual).join(",")+" IN ACCESS EXCLUSIVE MODE NOWAIT;\n"+
  guard(snapshotQuery,installed,"R25_RECOVERY_CATALOG_DRIFT")+dormant+
  "DO $r25_marker_guard$ BEGIN\n"+markers+"\nEND $r25_marker_guard$;\n"+
  guard(storageAndHistorical,preserved,"R25_RECOVERY_LEGACY_DRIFT")+
  [triggers,dropChecks,dropIndexes,dropCols,restoreChecks,dropFunctions,dropNewTables].join("\n")+
  "\n"+guard(snapshotQuery,before,"R25_RECOVERY_CATALOG_NOT_RESTORED")+
  guard(storageAndHistorical,preserved,"R25_RECOVERY_DATA_NOT_PRESERVED");
 const end="SELECT 'R25_RECOVERY_COMMIT_OK';\nCOMMIT;\n";
 const trial=(injected="",withMarker=true)=>"BEGIN;\n"+(withMarker?marker:"")+injected+"\n"+body+end;
 assert.doesNotMatch(trial(),/\bDROP\s+(?:SCHEMA|TABLE)\s+[^;\n]*\bCASCADE\b/i);
 const stillInstalled=()=>{assert.deepEqual(snapshot(),installed);assert.deepEqual(JSON.parse(exec(queryRO(storageAndHistorical))),preserved);exec(p.verifyDormant);};
 exec(trial("",false),/R25_RECOVERY_FIXTURE_ONLY/);stillInstalled();
 exec(trial("ALTER TABLE public.schoolnet_schools ADD COLUMN qa_recovery_drift text;"),/R25_RECOVERY_CATALOG_DRIFT/);stillInstalled();
 exec(trial("GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_r25_family_list() TO authenticated;"),/R25_RECOVERY_CATALOG_DRIFT/);stillInstalled();
 // Legitimate fixture action, then deliberate refusal. Failed transaction rolls the action back.
 const activity=qa.claims(8)+"SELECT schoolnet_private.r25_config_set("+school+",0,'simplified','QA postcommit refusal');\n";
 exec(trial(activity),/R25_G4_NONEMPTY_NEW_TABLE/);stillInstalled();
 // Failure *after* all inverse statements must also leave the installation intact.
 const injectedFailure=trial().replace(end,"DO $qa_fail$ BEGIN RAISE EXCEPTION 'R25_RECOVERY_INJECTED_FAILURE'; END $qa_fail$;\nCOMMIT;\n");
 assert.notEqual(injectedFailure,trial());
 exec(injectedFailure,/R25_RECOVERY_INJECTED_FAILURE/);stillInstalled();
 // This is a separate committed inverse, not a rollback of the installation transaction.
 assert.equal(exec(trial()),"R25_RECOVERY_COMMIT_OK");
 assert.deepEqual(snapshot(),before);
 assert.deepEqual(JSON.parse(exec(queryRO(storageAndHistorical))),preserved);
 assert.deepEqual(JSON.parse(exec(queryRO(historicQuery))),rowsBefore);
 const restored=capture();
 assert.deepEqual(restored,original);
 // Actual private Storage file created by the previous integrated fixture.
 const expected=Buffer.from("%PDF-1.4\n"+"A".repeat(1024)+"\n%%EOF\n");
 const res=await qa.http("/storage/v1/object/authenticated/"+qa.BUCKET+"/qa-legacy/fixture.pdf",{headers:qa.authHeaders(qa.env.SERVICE_ROLE_KEY,qa.env.SERVICE_ROLE_KEY)});
 assert.equal(res.status,200);assert.equal(hash(Buffer.from(await res.arrayBuffer())),hash(expected));
 for(const who of ["anon",5,9])await qa.assertPrivate(who,"qa-legacy/fixture.pdf");
 exec("NOTIFY pgrst, 'reload schema';");
 for(let i=0;i<30;i++){const r=await qa.rpc(6,"get_my_role",{});if(r.status===200){assert.equal(r.data,"teacher");break;}assert.ok(i<29,"Legacy RPC failed");await new Promise(r=>setTimeout(r,500));}
 console.log("R25_POSTCOMMIT_RECOVERY_PASS: 25 restored CHECKs, 10 null markers, 12 added table constraints + 1 constraint-trigger catalog entry, 18 legacy triggers, 7 legacy indexes, 13 empty new tables, 160 new functions; original catalog and historical rows + private PDF bytes preserved");
 console.log("R25_POSTCOMMIT_DENIAL_PASS: missing marker, schema drift, ACL activation, nonempty R25, injected inverse failure (5/5); no hosted SQL");
}
