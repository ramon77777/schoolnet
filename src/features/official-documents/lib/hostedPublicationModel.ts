// C4: pure, fail-closed UI contract for the single hosted specimen pilot.
// This does not grant any access; every action is independently checked by SQL.
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const HASH=/^[0-9a-f]{64}$/;
export const PILOT_URL="https://anttmbhaphkhmkoqsofd.supabase.co";
export const PILOT_OFFICIAL_ORIGIN="https://schoolnet-snowy.vercel.app";
export const PILOT_SCOPE={schoolId:"815e981c-b28a-4007-8f1a-7c5d53b7923e",schoolYearId:"9583e1c8-528e-42f8-ac43-197da5a988d0",classId:"87c9efab-0a3d-4926-b713-cea0e35c0e32",periodId:"1908827c-7349-442c-9ff8-8ff33835636e"} as const;
export type PilotRole="school_admin"|"parent"|"student";
export type PilotViewer={id:string;role:string;isDemo?:boolean};
export function publicationPilotEnabled(env:{dev:boolean;prod?:boolean;productionReleased?:boolean;optIn:unknown;origin:string;url:string}){
 if(env.url.replace(/\/$/,"")!==PILOT_URL)return false;
 // Once released, only the exact official production origin is permitted.
 // A development env variable, preview, query string or browser storage
 // cannot open production. SQL remains the authority for nominative access.
 if(env.productionReleased===true)return env.prod===true&&!env.dev&&env.origin===PILOT_OFFICIAL_ORIGIN;
 return env.prod!==true&&env.dev&&env.optIn==="1"&&["http://localhost:5173","http://127.0.0.1:5173"].includes(env.origin);
}
export function allowedViewer(user:PilotViewer|null|undefined,role:PilotRole){
 return !!user&&!user.isDemo&&user.role===role&&isUuid(user.id);
}
export const isUuid=(v:unknown):v is string=>typeof v==="string"&&UUID.test(v);
export const isHash=(v:unknown):v is string=>typeof v==="string"&&HASH.test(v);
const obj=(v:unknown):v is Record<string,unknown>=>!!v&&typeof v==="object"&&!Array.isArray(v);
const keys=(v:Record<string,unknown>,names:string)=>Object.keys(v).sort().join(",")===names.split(",").sort().join(",");
const integer=(v:unknown,min:number,max:number):v is number=>typeof v==="number"&&Number.isSafeInteger(v)&&v>=min&&v<=max;
const version=(v:unknown)=>integer(v,1,200),revision=(v:unknown)=>integer(v,1,50),bytes=(v:unknown)=>integer(v,500,1048576);
const when=(v:unknown):v is string=>typeof v==="string"&&v.length<=40&&Number.isFinite(Date.parse(v));
const labels=(v:Record<string,unknown>)=>v.specimen===true&&v.schoolName==="Collège Test Code Auto"&&v.schoolYear==="2026-2027"&&v.className==="6e A"&&v.periodName==="Premier trimestre";
type Labels={schoolName:string;schoolYear:string;className:string;periodName:string;specimen:true};
export type PilotDocument=Labels&{caseId:string;publicationId:string;revision:number;bytes:number};
type Authorization={eventId:string;status:"authorized_pending_checks"|"authorization_cancelled";version:number;revision:number;sha256:string};
type Publication={eventId:string;status:"published_specimen"|"withdrawn_specimen";version:number;revision:number;currentRevision:boolean};
type PublicationRequest={requestId:string;expiresAt:string;current:boolean};
export type Controls=Labels&{
 available:true;caseId:string;version:number;revision:number;state:"submitted"|"correction_requested"|"refused"|"approved";
 capabilities:{authorize:boolean;request:boolean;finalize:boolean;withdraw:boolean};
 document:{sha256:string;bytes:number}|null;authorization:Authorization|null;request:PublicationRequest|null;publication:Publication|null;
};
export type ControlResult=Controls|{available:false};
export function parseControls(v:unknown):ControlResult{
 if(obj(v)&&keys(v,"available")&&v.available===false)return {available:false};
 if(!obj(v)||!keys(v,"available,caseId,version,revision,state,schoolName,schoolYear,className,periodName,specimen,capabilities,document,authorization,request,publication")||v.available!==true||!labels(v)||!isUuid(v.caseId)||!version(v.version)||!revision(v.revision)||!["submitted","correction_requested","refused","approved"].includes(String(v.state)))throw Error("CONTROLS_INVALID");
 const c=v.capabilities,d=v.document,a=v.authorization,r=v.request,p=v.publication;
 if(!obj(c)||!keys(c,"authorize,request,finalize,withdraw")||!Object.values(c).every(x=>typeof x==="boolean"))throw Error("CONTROLS_INVALID");
 if(d!==null&&(!obj(d)||!keys(d,"sha256,bytes")||!isHash(d.sha256)||!bytes(d.bytes)||v.state!=="approved"||Number(v.revision)<2))throw Error("CONTROLS_INVALID");
 if(a!==null&&(!obj(a)||!keys(a,"eventId,status,version,revision,sha256")||!isUuid(a.eventId)||!["authorized_pending_checks","authorization_cancelled"].includes(String(a.status))||!version(a.version)||!integer(a.revision,2,50)||!isHash(a.sha256)||Number(a.version)>Number(v.version)||Number(a.revision)>Number(v.revision)))throw Error("CONTROLS_INVALID");
 if(r!==null&&(!a||!obj(r)||!keys(r,"requestId,expiresAt,current")||!isUuid(r.requestId)||!when(r.expiresAt)||typeof r.current!=="boolean"))throw Error("CONTROLS_INVALID");
 if(p!==null&&(!obj(p)||!keys(p,"eventId,status,version,revision,currentRevision")||!isUuid(p.eventId)||!["published_specimen","withdrawn_specimen"].includes(String(p.status))||!version(p.version)||!integer(p.revision,2,50)||typeof p.currentRevision!=="boolean"||Number(p.version)>Number(v.version)||Number(p.revision)>Number(v.revision)||p.currentRevision!==(p.version===v.version&&p.revision===v.revision&&v.state==="approved")))throw Error("CONTROLS_INVALID");
 return v as unknown as Controls;
}
export function parseDocuments(v:unknown):PilotDocument[]{
 if(!Array.isArray(v)||v.length>1||!v.every(x=>obj(x)&&keys(x,"caseId,publicationId,revision,bytes,schoolName,schoolYear,className,periodName,specimen")&&labels(x)&&isUuid(x.caseId)&&isUuid(x.publicationId)&&integer(x.revision,2,50)&&bytes(x.bytes)))throw Error("DOCUMENTS_INVALID");
 return v as PilotDocument[];
}
export type DownloadProof={caseId:string;publicationId:string;revision:number;bytes:number;sha256:string;sourceDigest:string;fingerprint:string;schoolId:string;schoolYearId:string;classId:string;periodId:string};
export function parseDownloadProof(v:unknown,doc:PilotDocument):DownloadProof{
 if(!obj(v)||!keys(v,"caseId,publicationId,revision,schoolId,schoolYearId,classId,periodId,sourceDigest,sha256,bytes,fingerprint")||!Object.entries(PILOT_SCOPE).every(([k,id])=>v[k]===id)||v.caseId!==doc.caseId||v.publicationId!==doc.publicationId||v.revision!==doc.revision||v.bytes!==doc.bytes||!isHash(v.sha256)||!isHash(v.sourceDigest)||!isHash(v.fingerprint))throw Error("PROOF_INVALID");
 return v as unknown as DownloadProof;
}
export type PublicationAction="authorize"|"cancel"|"request"|"finalize"|"withdraw";
export const ACTION_LABELS:Record<PublicationAction,string>={authorize:"Autoriser la publication",cancel:"Annuler l’autorisation",request:"Demander la publication",finalize:"Publier le bulletin",withdraw:"Retirer la publication"};
export function publicationReadiness(c:Controls,now:number){
 const approved=c.state==="approved"&&!!c.document&&c.revision>=2;
 const authorized=approved&&c.authorization?.status==="authorized_pending_checks"&&c.authorization.version===c.version&&c.authorization.revision===c.revision&&c.authorization.sha256===c.document?.sha256;
 const requested=authorized&&!!c.request&&c.request.current&&Date.parse(c.request.expiresAt)>now;
 const published=c.publication?.status==="published_specimen";
 const withdrawn=c.publication?.status==="withdrawn_specimen";
 const newRevisionRequired=!!withdrawn&&c.publication?.revision===c.revision;
 const mayPrepare=!published&&!newRevisionRequired;
 return {approved,authorized,requested,published,withdrawn,newRevisionRequired,
  actions:{
   authorize:mayPrepare&&approved&&!authorized&&c.capabilities.authorize,
   cancel:!published&&c.authorization?.status==="authorized_pending_checks"&&c.capabilities.authorize,
   request:mayPrepare&&authorized&&!requested&&c.capabilities.request,
   finalize:mayPrepare&&requested&&c.capabilities.finalize,
   withdraw:!!published&&c.capabilities.withdraw,
  }};
}
export type Command={action:PublicationAction;endpoint:string;kind:"rpc"|"edge";body:Record<string,string|number|null>;expectedStatus:string;caseId:string;revision:number};
export function planPublication(c:Controls,action:PublicationAction,reason:string,key:string,now:number):Command{
 if(!isUuid(key)||!publicationReadiness(c,now).actions[action])throw Error("ACTION_NOT_AVAILABLE");
 const why=reason.trim(),needsReason=action==="cancel"||action==="withdraw";
 if(needsReason?(why.length<5||why.length>2000):why!=="")throw Error("REASON_INVALID");
 const a=c.authorization,p=c.publication,r=c.request,d=c.document;
 const cmd=(endpoint:string,body:Command["body"],expectedStatus:string,rev=c.revision,kind:Command["kind"]="rpc"):Command=>({action,endpoint,body,expectedStatus,caseId:c.caseId,revision:rev,kind});
 if(action==="authorize")return cmd("publication_authorize",{p_case:c.caseId,p_version:c.version,p_sha:d!.sha256,p_action:"authorize",p_expected:a?.eventId??null,p_key:key,p_reason:null},"authorized_pending_checks");
 if(action==="cancel")return cmd("publication_authorize",{p_case:c.caseId,p_version:a!.version,p_sha:a!.sha256,p_action:"cancel",p_expected:a!.eventId,p_key:key,p_reason:why},"authorization_cancelled",a!.revision);
 if(action==="request")return cmd("publication_request",{p_case:c.caseId,p_version:c.version,p_event:a!.eventId,p_sha:d!.sha256,p_previous:r?.requestId??null,p_key:key},"requested_pending_final_check");
 if(action==="finalize")return cmd("schoolnet-pilot-publication",{caseId:c.caseId,version:c.version,requestId:r!.requestId,sha256:d!.sha256,previousEventId:p?.eventId??null,idempotencyKey:key},"published_specimen",c.revision,"edge");
 return cmd("publication_withdraw",{p_case:c.caseId,p_expected:p!.eventId,p_key:key,p_reason:why},"withdrawn_specimen",p!.revision);
}
export function validateCommandResult(v:unknown,cmd:Command){
 if(!obj(v)||v.caseId!==cmd.caseId||v.status!==cmd.expectedStatus||typeof v.replayed!=="boolean")throw Error("ACTION_UNCONFIRMED");
 if(cmd.action==="request"){
  if(!keys(v,"requestId,caseId,authorizationEventId,version,revision,expiresAt,status,replayed,publicationEnabled")||!isUuid(v.requestId)||v.version!==cmd.body.p_version||v.revision!==cmd.revision||v.publicationEnabled!==false||v.authorizationEventId!==cmd.body.p_event||!when(v.expiresAt))throw Error("ACTION_UNCONFIRMED");
 }else{
  if(!isUuid(v.eventId))throw Error("ACTION_UNCONFIRMED");
  if(cmd.action==="authorize"||cmd.action==="cancel"){
   if(!keys(v,"eventId,caseId,caseVersion,documentRevision,status,sha256,replayed,publicationEnabled")||v.caseVersion!==cmd.body.p_version||v.documentRevision!==cmd.revision||v.sha256!==cmd.body.p_sha||v.publicationEnabled!==false)throw Error("ACTION_UNCONFIRMED");
  }else if(v.revision!==cmd.revision||cmd.action==="finalize"&&(!keys(v,"caseId,eventId,revision,status,replayed,recipientAccessRequiresVerification")||v.recipientAccessRequiresVerification!==true)||cmd.action==="withdraw"&&(!keys(v,"eventId,caseId,revision,status,replayed,familyAccessEnabled")||v.familyAccessEnabled!==false))throw Error("ACTION_UNCONFIRMED");
 }
}
