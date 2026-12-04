// S4-D.6 TRUSTED LOCAL WORKER — never import this from the Vite frontend.
// Generates PDF only from an approved immutable V2 snapshot in disposable Docker,
// then uploads to a private Supabase Storage bucket. No signed/public URL.
import {spawnSync} from "node:child_process";
import {fileURLToPath} from "node:url";
import {join} from "node:path";
import {createHash} from "node:crypto";
import {createClient} from "@supabase/supabase-js";
import {renderPrivateLabBulletin} from "./lib/schoolnetPrivatePdf.mjs";

const ROOT=fileURLToPath(new URL("../",import.meta.url));
const WORK=join(ROOT,"tests","s4c3c35-supabase-ci");
const DATABASE="supabase_db_schoolnet_s4c3c35_full_auth_http_ci";
const API="http://127.0.0.1:55421";
const BUCKET="schoolnet-v8-s4d6-private-lab";
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const HASH=/^[0-9a-f]{64}$/;
function run(binary,args,opts={}){
  const p=spawnSync(binary,args,{
    cwd:opts.cwd||ROOT,input:opts.input,encoding:"utf8",
    timeout:90_000,maxBuffer:5_000_000,
    ...(process.platform==="win32"&&binary.endsWith(".cmd")?{shell:true}:{}),
  });
  if(p.error||p.status!==0)throw Error("S4D6_ISOLATED_WORKER_TOOL_FAILED");
  return p.stdout.trim();
}
function envFrom(text){
  const values={};
  for(const line of text.split(/\r?\n/)){
    const m=line.match(/^([A-Z_]+)=(.*)$/);
    if(m)values[m[1]]=m[2].replace(/^["']|["']$/g,"");
  }
  return values;
}
function localStatus(){
  let stdout;
  try{stdout=run(process.platform==="win32"?"supabase.exe":"supabase",
      ["status","-o","env"],{cwd:WORK});}
  catch{stdout=run(process.platform==="win32"?"npx.cmd":"npx",
      ["--yes","supabase@2.122.1","status","-o","env"],{cwd:WORK});}
  const status=envFrom(stdout);
  if(status.API_URL!==API||!status.SERVICE_ROLE_KEY||!status.ANON_KEY)
    throw Error("S4D6_LOCAL_SUPABASE_REQUIRED");
  const cfg=run("docker",["ps","--format","{{.Names}}"]).split(/\r?\n/);
  if(!cfg.includes(DATABASE))throw Error("S4D6_DISPOSABLE_DATABASE_NOT_RUNNING");
  return status;
}
function db(sql){
  return run("docker",[
    "exec","-i",DATABASE,"psql","-X","-At","-U","postgres","-d","postgres",
    "-v","ON_ERROR_STOP=1","-c",sql,
  ]);
}
function parseJson(s,label){
  try{return JSON.parse(s.split(/\r?\n/).find(line=>line.startsWith("{"))||"");}
  catch{throw Error("S4D6_INVALID_"+label);}
}
const quote=s=>{
  if(typeof s!=="string"||!s||!/^[-a-z0-9/.]+$/i.test(s))
    throw Error("S4D6_INVALID_SQL_VALUE");
  return "'"+s+"'";
};
const browserRequest=process.argv.length===9&&process.argv[5]==="--expected-version"&&process.argv[7]==="--actor";
const pedagogical=(process.argv.length===5||browserRequest)&&process.argv[2]==="--case-id"&&process.argv[4]==="--pedagogical";
const expectedVersion=browserRequest?Number(process.argv[6]):null,expectedActor=browserRequest?process.argv[8]:null;
if(browserRequest&&(!pedagogical||!Number.isSafeInteger(expectedVersion)||expectedVersion<1||expectedVersion>200||!UUID.test(expectedActor)))throw Error("S4G5C2_INVALID_WORKER_SCOPE");
const expectedCase=(pedagogical||process.argv.length===4)&&process.argv[2]==="--case-id"?process.argv[3]:null;
if(!expectedCase||!UUID.test(expectedCase))
  throw Error("S4D6_USE_CASE_ID_UUID_ONLY");
const status=localStatus();
const value=quote(expectedCase);
const pedagogicalInstalled=db("SELECT (to_regprocedure('schoolnet_private.s4g5a_pdf_source(uuid)') IS NOT NULL)::text;")==="true";
if(pedagogical!==pedagogicalInstalled)throw Error("S4G5A_EXPLICIT_MATCHING_LOCAL_MODE_REQUIRED");
function withApprover(sql){
 const guard=browserRequest?
 "PERFORM 1 FROM public.classes WHERE id=(SELECT class_id FROM schoolnet_private.school_bulletin_v2_cases WHERE id="+value+") FOR UPDATE; "+
 "PERFORM 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE id="+value+" AND state='approved' AND row_version="+expectedVersion+" AND approver_id="+quote(expectedActor)+"::uuid FOR UPDATE; "+
 "IF NOT FOUND THEN RAISE EXCEPTION 'S4G5C2_STALE_WORKER_SCOPE'; END IF; ":"";
 return "BEGIN; SET LOCAL lock_timeout='3s'; DO $actor$ BEGIN "+guard+"PERFORM set_config('request.jwt.claim.sub',"+
 (browserRequest?quote(expectedActor):"(SELECT approver_id::text FROM schoolnet_private.school_bulletin_v2_cases WHERE id="+value+")")+",true); END $actor$; "+
 sql+" COMMIT;";
}
const snapSql="SELECT jsonb_build_object("+
 " 'caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,"+
 " 'classId',c.class_id,'periodId',c.period_id,'studentId',c.student_id,"+
 " 'snapshotId',s.id,'documentRevision',c.document_revision,"+
 " 'sourceDigest',s.source_digest,'projection',s.source_projection,"+
 " 'caseState',c.state) FROM schoolnet_private.school_bulletin_v2_cases c"+
 " JOIN schoolnet_private.school_bulletin_v2_snapshots s ON s.school_id=c.school_id"+
 " AND s.id=c.snapshot_id AND s.document_revision=c.document_revision"+
 " JOIN schoolnet_private.school_bulletin_v2_policy_versions p ON p.school_id=c.school_id"+
 " AND p.id=s.policy_id AND p.status='approved' AND p.required_fields='[]'::jsonb"+
 " JOIN public.schoolnet_schools sc ON sc.id=c.school_id AND sc.status='active'"+
 " JOIN public.profiles admin ON admin.id=c.approver_id AND admin.role::text='school_admin'"+
 " JOIN public.schoolnet_school_memberships m ON m.school_id=c.school_id"+
 " AND m.user_id=c.approver_id AND m.member_role='school_admin'"+
 " AND m.status='active' AND m.revoked_at IS NULL"+
 " JOIN schoolnet_private.school_bulletin_v2_grants g ON g.school_id=c.school_id"+
 " AND g.user_id=c.approver_id AND g.capability='decide' AND g.mandate_verified"+
 " AND g.revoked_at IS NULL AND g.valid_from<=now() AND g.valid_until>now()"+
 " WHERE c.id="+value+" AND c.state IN ('approved','authorized_for_publication')"+
 " AND c.requester_id IS NOT NULL AND c.requester_id<>c.approver_id"+
 " AND s.school_year_id=c.school_year_id AND s.class_id=c.class_id"+
 " AND s.period_id=c.period_id AND s.student_id=c.student_id"+
 " AND encode(sha256(convert_to(s.source_projection::text,'UTF8')),'hex')=s.source_digest"+
 " AND EXISTS (SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e"+
 " WHERE e.case_id=c.id AND e.action='approval_granted' AND e.actor_id=c.approver_id"+
 " AND e.from_version >= COALESCE((SELECT max(x.to_version) FROM"+
 " schoolnet_private.school_bulletin_v2_events x WHERE x.case_id=c.id"+
 " AND x.action='revision_started'),1))"+
 " LIMIT 1;";
const readPedagogical=()=>parseJson(db(withApprover("SELECT schoolnet_private.s4g5a_pdf_source("+value+"::uuid);")),"APPROVED_PEDAGOGICAL_SNAPSHOT");
const snapshot=pedagogical?readPedagogical():parseJson(db(snapSql),"APPROVED_SNAPSHOT");
if(snapshot.caseId!==expectedCase||!HASH.test(snapshot.sourceDigest))
  throw Error("S4D6_SNAPSHOT_NOT_APPROVED");
// Re-evaluate live source under the previously approving admin's DB identity.
// This happens only inside disposable localhost with trusted postgres owner.
const actorSql="BEGIN; SELECT set_config('request.jwt.claim.sub',"+
 "(SELECT approver_id::text FROM schoolnet_private.school_bulletin_v2_cases"+
 " WHERE id="+value+"),true);"+
 " SELECT encode(sha256(convert_to(schoolnet_private.school_report_card_preview("+
 quote(snapshot.schoolId)+"::uuid,"+quote(snapshot.periodId)+"::uuid,"+
 quote(snapshot.classId)+"::uuid,"+quote(snapshot.studentId)+"::uuid"+
 ")::text,'UTF8')),'hex'); ROLLBACK;";
const liveDigest=pedagogical?readPedagogical().sourceDigest:db(actorSql).split(/\r?\n/).find(line=>HASH.test(line));
if(liveDigest!==snapshot.sourceDigest)
  throw Error("S4D6_APPROVED_SNAPSHOT_SOURCE_CHANGED");
const {bytes,sha256,info}=renderPrivateLabBulletin(snapshot);
const storage=createClient(API,status.SERVICE_ROLE_KEY,{
  auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false},
});
async function prepare(){
  const {data:existingBucket,error:getError}=await storage.storage.getBucket(BUCKET);
  if(getError){
    const {error:createError}=await storage.storage.createBucket(BUCKET,{
      public:false,fileSizeLimit:1_048_576,allowedMimeTypes:["application/pdf"],
    });
    if(createError)throw Error("S4D6_PRIVATE_BUCKET_SETUP_FAILED");
  }else if(existingBucket.public!==false)throw Error("S4D6_BUCKET_MUST_BE_PRIVATE");
  const {data:bucket,error:checkError}=await storage.storage.getBucket(BUCKET);
  if(checkError||!bucket||bucket.public!==false)
    throw Error("S4D6_BUCKET_PRIVACY_NOT_VERIFIED");
  const objectPath=[
    info.schoolId,info.schoolYearId,info.classId,info.periodId,
    info.caseId,"revision-"+info.documentRevision+"-"+info.sourceDigest+"-"+sha256+".pdf"
  ].join("/");
  const priorSql="SELECT jsonb_build_object("+
   "'bucketId',bucket_id,'objectPath',object_path,'pdfSha256',pdf_sha256,"+
   "'sourceDigest',source_digest,'bytes',bytes,'revision',document_revision)"+
   " FROM schoolnet_private.school_bulletin_v2_pdf_artifacts"+
   " WHERE case_id="+value+" AND document_revision="+info.documentRevision+";";
  const priorRaw=db(priorSql);
  if(priorRaw){
    const prior=parseJson(priorRaw,"PRIOR_ARTIFACT");
    if(prior.bucketId!==BUCKET||prior.objectPath!==objectPath||
      prior.pdfSha256!==sha256||prior.sourceDigest!==info.sourceDigest||
      prior.bytes!==bytes.length||prior.revision!==info.documentRevision)
      throw Error("S4D6_EXISTING_ARTIFACT_CONFLICT");
    const {data:blob,error:downloadError}=await storage.storage.from(BUCKET).download(objectPath);
    if(downloadError||!blob)throw Error("S4D6_PREPARED_OBJECT_MISSING");
    const stored=Buffer.from(await blob.arrayBuffer());
    if(stored.length!==bytes.length||createHash("sha256").update(stored).digest("hex")!==sha256)
      throw Error("S4D6_PRIVATE_OBJECT_TAMPERED");
    if(pedagogical&&readPedagogical().sourceDigest!==info.sourceDigest)throw Error("S4D6_APPROVED_SNAPSHOT_SOURCE_CHANGED");
    return {result:"ALREADY_PREPARED",info};
  }
  const {error:uploadError}=await storage.storage.from(BUCKET).upload(objectPath,bytes,{
    contentType:"application/pdf",cacheControl:"0",upsert:false,
  });
  if(uploadError)throw Error("S4D6_PRIVATE_UPLOAD_FAILED");
  try{
    const {data:blob,error:readError}=await storage.storage.from(BUCKET).download(objectPath);
    if(readError||!blob)throw Error("S4D6_PRIVATE_OBJECT_UNREADABLE");
    const saved=Buffer.from(await blob.arrayBuffer());
    if(saved.length!==bytes.length||createHash("sha256").update(saved).digest("hex")!==sha256)
      throw Error("S4D6_PRIVATE_OBJECT_HASH_MISMATCH");
    const ledger="INSERT INTO schoolnet_private.school_bulletin_v2_pdf_artifacts("+
     "school_id,case_id,snapshot_id,document_revision,bucket_id,object_path,"+
     "pdf_sha256,source_digest,bytes) VALUES ("+
     quote(info.schoolId)+"::uuid,"+value+"::uuid,"+quote(info.snapshotId)+"::uuid,"+
     info.documentRevision+","+quote(BUCKET)+","+quote(objectPath)+","+
     quote(sha256)+","+quote(info.sourceDigest)+","+bytes.length+
     ") RETURNING id;";
    const inserted=pedagogical?db(withApprover(
     "SELECT schoolnet_private.s4g5a_register_pdf("+value+"::uuid,"+quote(info.snapshotId)+"::uuid,"+
     info.documentRevision+","+quote(info.sourceDigest)+","+quote(sha256)+","+bytes.length+","+quote(objectPath)+");"
    )):db(ledger);
    // psql without -q may append the "INSERT 0 1" command tag AFTER
    // RETURNING id. Recognize an exact UUID line, not the whole stdout.
    const registeredId=inserted.split(/\r?\n/).map(line=>line.trim())
      .find(line=>UUID.test(line));
    if(!registeredId)throw Error("S4D6_LEDGER_NOT_RECORDED");
    return {result:"PREPARED",info};
  }catch(error){
    // Storage and PostgreSQL are not one transaction. NEVER delete an object
    // after its immutable metadata may have committed; avoid orphaned ledgers.
    let anyCommitted=false;
    try{
      anyCommitted=Number(db("SELECT count(*) FROM "+
       "schoolnet_private.school_bulletin_v2_pdf_artifacts"+
       " WHERE case_id="+value+" AND document_revision="+info.documentRevision+";").split(/\r?\n/)[0])>0;
    }catch{
      // Unknown commit status: preserve the object for controlled reconciliation.
      anyCommitted=true;
    }
    if(!anyCommitted){
      await storage.storage.from(BUCKET).remove([objectPath]).catch(()=>{});
    }
    throw error;
  }
}
const result=await prepare();
console.log("S4D6_PRIVATE_PDF_"+result.result+
  " case="+result.info.caseId+" revision="+result.info.documentRevision+
  " sha256="+sha256+" bytes="+bytes.length);
