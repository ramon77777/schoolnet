// Isolated SQL bridge qualification, with actual approved source and rendered
// bytes. The only grants are inside a transaction that rolls back.
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {renderR25ProfessionalBulletin} from "../../supabase/proposals/r25-professional-pdf/schoolnetR25ProfessionalPdf.mjs";
export const pdfWorkerName="schoolnet_bulletin_r25_pdf_worker";
export const pdfWorkerSig="uuid,uuid,integer,text,uuid,uuid,bigint,text,integer,text,bytea";
export const pdfWorkerFunctions=["public."+pdfWorkerName+"("+pdfWorkerSig+")","schoolnet_private.r25_api_pdf_worker("+pdfWorkerSig+")"];
export const pdfWorkerTable="schoolnet_private.school_bulletin_r25_pdf_reservations";
export const grantPdfWorker=pdfWorkerFunctions.map(f=>"GRANT EXECUTE ON FUNCTION "+f+" TO service_role;").join(" ");
export const revokePdfWorker=pdfWorkerFunctions.map(f=>"REVOKE EXECUTE ON FUNCTION "+f+" FROM service_role;").join(" ");
export function installPdfWorker(exec){
 exec(readFileSync("supabase/proposals/r25e2a_pdf_worker_CANDIDATE_ONLY.sql","utf8"));
 exec(readFileSync("supabase/proposals/r25f2c2c1_revision_pdf_foundations_CANDIDATE_ONLY.sql","utf8"));
 exec(readFileSync("supabase/proposals/r25f2c2c2_revision_pdf_service_CANDIDATE_ONLY.sql","utf8"));
 assertPdfWorkerClosed(exec);
 assert.equal(exec("SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid='"+pdfWorkerTable+"'::regclass AND contype='p'"),"PRIMARY KEY (case_id, document_revision)");
 assert.equal(exec("SELECT count(*) FROM pg_trigger WHERE tgrelid='"+pdfWorkerTable+"'::regclass AND tgname IN ('r25_pdf_reservation_immutable','r25_pdf_reservation_no_truncate','r25_pdf_reservation_revision_guard') AND NOT tgisinternal"),"3");
 assert.equal(exec("SELECT relrowsecurity FROM pg_class WHERE oid='"+pdfWorkerTable+"'::regclass"),"t");
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r WHERE has_table_privilege(r,'"+pdfWorkerTable+"','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(r,'"+pdfWorkerTable+"','SELECT,INSERT,UPDATE,REFERENCES')"),"0");
}
export function assertPdfWorkerClosed(exec){
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN unnest(ARRAY["+pdfWorkerFunctions.map(f=>"'"+f+"'").join(",")+"]) f WHERE has_function_privilege(r,to_regprocedure(f),'EXECUTE')"),"0");
}
export function testPdfWorker({exec,claims,q,lit,session,school,cid,rendered,content,wrong,path,fp,revision=1,retain=false}){
 const caseVersion=3*revision;
 const n="schoolnet_private.",artifact=n+"school_bulletin_v2_pdf_artifacts",visa=n+"school_bulletin_v2_pilot_visas",sha=rendered.sha256,bytes=rendered.bytes.length;
 const setup="BEGIN; GRANT USAGE ON SCHEMA schoolnet_private TO service_role; "+grantPdfWorker+" ";
 const service="SET LOCAL ROLE service_role; SELECT set_config('request.jwt.claims','{\"role\":\"service_role\"}',true); ";
 const call=(action,opts={})=>{
  const f=action!=="source",write=["register","visa"].includes(action),v={school,case:cid,version:caseVersion,actor:q(7),session:session(7),exp:"extract(epoch from clock_timestamp()+interval '30 minutes')::bigint",sha:f?lit(sha):"NULL",bytes:f?bytes:"NULL",fp:write?lit(fp):"NULL",body:write?content:"NULL",...opts};
  return "SELECT public."+pdfWorkerName+"("+[v.school,v.case,v.version,lit(action),v.actor,v.session,v.exp,v.sha,v.bytes,v.fp,v.body].join(",")+");";
 };
 const run=(sql,denial)=>exec(setup+service+sql+" RESET ROLE; ROLLBACK;",denial);
 const count="SELECT jsonb_build_object('reservations',(SELECT count(*) FROM "+pdfWorkerTable+"),'artifacts',(SELECT count(*) FROM "+artifact+"),'visas',(SELECT count(*) FROM "+visa+"));";
 const empty=()=>assert.deepEqual(JSON.parse(exec(count)),{reservations:0,artifacts:0,visas:0});
 assertPdfWorkerClosed(exec);empty();
 exec("BEGIN; SET LOCAL ROLE service_role; SELECT set_config('request.jwt.claims','{\"role\":\"service_role\"}',true); "+call("source")+" ROLLBACK;",/42501/);
 exec(setup+"SET LOCAL ROLE authenticated; "+claims(7)+call("source")+" ROLLBACK;",/42501/);
 // Even an accidentally granted wrapper/gate cannot be called under a user role.
 exec(setup+"GRANT USAGE ON SCHEMA schoolnet_private TO authenticated; "+pdfWorkerFunctions.map(f=>"GRANT EXECUTE ON FUNCTION "+f+" TO authenticated;").join(" ")+" SET LOCAL ROLE authenticated; "+claims(7)+call("source")+" ROLLBACK;",/R25_PDF_WORKER_DENIED/);
 const source=JSON.parse(run(call("source")));
 assert.equal(source.caseId,cid.slice(1,-1));assert.equal(source.caseVersion,caseVersion);assert.equal(source.expected.documentRevision,revision);assert.equal(source.specimenOnly,true);
 assert.equal(source.reservationSha256,null);assert.equal(source.artifactId,null);assert.equal(source.visaId,null);
 assert.equal(renderR25ProfessionalBulletin(source.source,source.expected,source.sourceText).sha256,sha);
 run(call("source",{actor:q(6),session:session(6)}),/R25_PDF_WORKER_DENIED/);
 run(call("source",{actor:q(8),session:session(8)}),/R25_PDF_WORKER_DENIED/);
 run(call("source",{session:session(6)}),/S4G6B25_SESSION_DENIED/);
 run(call("source",{school:q(26)}),/R25_PDF_WORKER_DENIED/);
 run(call("source",{version:caseVersion+1}),/R25_PDF_VERSION/);
 run(call("source",{sha:lit(sha)}),/R25_PDF_WORKER_INVALID/);
 run(call("inspect"),/R25_PDF_RESERVATION_CHANGED/);
 run(call("register"),/R25_PDF_RESERVATION_CHANGED/);
 run(call("reserve",{bytes:1048577}),/R25_PDF_WORKER_INVALID/);
 const reserve=call("reserve"),inspect=call("inspect"),register=call("register"),sign=call("visa");
 const first=JSON.parse(run(reserve+reserve));assert.equal(first.reserved,true);assert.equal(first.path,path);assert.equal(first.sha256,sha);
 assert.equal(exec(setup+service+reserve+" RESET ROLE; SELECT document_revision FROM "+pdfWorkerTable+" WHERE case_id="+cid+"; ROLLBACK;"),String(revision));
 // An otherwise identical reservation cannot be relabelled as another revision.
 const mismatch="INSERT INTO "+pdfWorkerTable+"(case_id,document_revision,school_id,scope_id,snapshot_id,case_version,actor_id,source_digest,pdf_sha256,bytes) SELECT case_id,"+(revision===1?2:1)+",school_id,scope_id,snapshot_id,case_version,actor_id,source_digest,pdf_sha256,bytes FROM "+pdfWorkerTable+" WHERE case_id="+cid+";";
 exec(setup+service+reserve+" RESET ROLE; "+claims(7)+mismatch+" ROLLBACK;",/R25_PDF_RESERVATION_REVISION/);
 run(reserve+call("reserve",{sha:lit("a".repeat(64))}),/R25_PDF_RESERVATION_CHANGED/);
 run(reserve+call("reserve",{bytes:bytes+1}),/R25_PDF_RESERVATION_CHANGED/);
 run(reserve+sign,/R25_PDF_MANIFEST_REQUIRED/);
 run(reserve+call("register",{body:wrong}),/R25_PDF_WORKER_INVALID/);
 run(reserve+call("register",{fp:lit("a".repeat(64))}),/R25_PDF_OBJECT_CHANGED/);
 const checked=JSON.parse(run(reserve+inspect));assert.equal(checked.fingerprint,fp);assert.equal(checked.artifactId,null);
 const registered=JSON.parse(run(reserve+register));assert.equal(registered.action,"register");assert.equal(registered.replayed,false);assert.equal(registered.visaId,null);assert.ok(registered.artifactId);
 assert.equal(JSON.parse(run(reserve+register+register)).replayed,true);
 const signed=JSON.parse(run(reserve+register+sign));assert.equal(signed.action,"visa");assert.equal(signed.replayed,false);assert.ok(signed.visaId);
 assert.equal(JSON.parse(run(reserve+register+sign+sign)).replayed,true);
 const all=JSON.parse(exec(setup+service+reserve+register+sign+" RESET ROLE; "+count+" ROLLBACK;"));assert.deepEqual(all,{reservations:1,artifacts:1,visas:1});
 assert.equal(exec(setup+service+reserve+" SELECT auth.jwt()->>'role'; RESET ROLE; ROLLBACK;"),"service_role");
 exec(setup+service+reserve+" RESET ROLE; DELETE FROM "+pdfWorkerTable+"; ROLLBACK;",/R25_CONFIG_IMMUTABLE/);
 exec(setup+"UPDATE public.assessment_submissions SET score=15; "+service+call("source")+" ROLLBACK;",/S4G6B_OBSOLETE_SOURCE/);
 empty();assertPdfWorkerClosed(exec);
 if(retain){
  assert.equal(revision,2);assert.equal(process.env.CI,"true");
  const hadUsage=exec("SELECT has_schema_privilege('service_role','schoolnet_private','USAGE')")==="t";
  // Retain only the exact prepared artifact in the disconnected R2 fixture;
  // temporary function/schema privileges are restored in the same transaction.
  exec(setup+service+reserve+register+sign+" RESET ROLE; "+revokePdfWorker+(hadUsage?"":" REVOKE USAGE ON SCHEMA schoolnet_private FROM service_role;")+" COMMIT;");
  assert.deepEqual(JSON.parse(exec(count)),{reservations:1,artifacts:1,visas:1});
  assertPdfWorkerClosed(exec);
  assert.equal(exec("SELECT has_schema_privilege('service_role','schoolnet_private','USAGE')"),hadUsage?"t":"f");
 }
 console.log("PASS R25 PDF WORKER SQL: service-only exact live source, deterministic digest, one immutable reservation, verified private object, register/visa separated and idempotent, ACL closed");
}
