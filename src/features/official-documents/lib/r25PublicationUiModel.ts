import type {PedEntry,PedDetail} from "./r25PedagogicalModel";
// Strict contracts for the actual R2.5 configuration and family SQL facades.
// UI role checks do not replace server authorization.
export const R25_PROJECT="https://anttmbhaphkhmkoqsofd.supabase.co";
export const R25_ORIGIN="https://schoolnet-snowy.vercel.app";
export type R25Role="admin"|"school_admin"|"parent"|"student"|"teacher";
export type R25Viewer={id:string;role:string;isDemo?:boolean};
export type R25Mode="simplified"|"advanced";
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const HASH=/^[0-9a-f]{64}$/;
export const isUuid=(v:unknown):v is string=>typeof v==="string"&&UUID.test(v);
const isHash=(v:unknown):v is string=>typeof v==="string"&&HASH.test(v);
const obj=(v:unknown):v is Record<string,unknown>=>!!v&&typeof v==="object"&&!Array.isArray(v);
const keys=(v:Record<string,unknown>,expected:string)=>Object.keys(v).sort().join(",")===expected.split(",").sort().join(",");
const int=(v:unknown,min:number,max:number):v is number=>typeof v==="number"&&Number.isSafeInteger(v)&&v>=min&&v<=max;
const label=(v:unknown,max=300):v is string=>typeof v==="string"&&v.trim().length>0&&v.length<=max;
const timestamp=(v:unknown):v is string=>typeof v==="string"&&v.length<=45&&/^\d{4}-\d{2}-\d{2}T/.test(v)&&Number.isFinite(Date.parse(v));
export const isMode=(v:unknown):v is R25Mode=>v==="simplified"||v==="advanced";
export function r25UiEnabled(env:{released:boolean;prod:boolean;dev:boolean;origin:string;url:string}){
 return env.released===true&&env.prod===true&&!env.dev&&env.origin===R25_ORIGIN&&env.url.replace(/\/$/,"")===R25_PROJECT;
}
export function allowedR25Viewer(user:R25Viewer|null|undefined,role:R25Role){
 return !!user&&!user.isDemo&&user.role===role&&isUuid(user.id)&&["admin","school_admin","parent","student","teacher"].includes(role);
}
export const modeName=(mode:R25Mode|null)=>mode==="simplified"?"Mode simplifié":mode==="advanced"?"Mode avancé":"Non configuré";
export type R25School={id:string;code:string;name:string;status:"active"};
export function parseSchools(value:unknown):R25School[]{
 if(!Array.isArray(value)||value.length>=1000||!value.every(v=>obj(v)&&keys(v,"id,code,name,status")&&isUuid(v.id)&&label(v.code,80)&&label(v.name,300)&&v.status==="active"))throw Error("SCHOOLS_INVALID");
 const rows=value as R25School[];
 if(new Set(rows.map(v=>v.id)).size!==rows.length)throw Error("SCHOOLS_INVALID");
 return rows;
}
export function allowedSchools(schools:R25School[],memberships:unknown,userId:string){
 if(!isUuid(userId)||!Array.isArray(memberships)||memberships.length>=1000||!memberships.every(v=>obj(v)&&keys(v,"school_id,user_id,member_role,status,revoked_at")&&isUuid(v.school_id)&&v.user_id===userId&&v.member_role==="school_admin"&&v.status==="active"&&v.revoked_at===null))throw Error("SCHOOLS_INVALID");
 const ids=new Set(memberships.map(v=>v.school_id));
 return schools.filter(s=>ids.has(s.id));
}
export type R25Config={schoolId:string;configured:boolean;configurationId:string|null;version:number;mode:R25Mode|null;configuredAt:string|null;canConfigure:boolean};
export function parseConfig(v:unknown,schoolId:string,role:"admin"|"school_admin"):R25Config{
 if(!isUuid(schoolId)||!obj(v)||!keys(v,"schoolId,configured,configurationId,version,mode,configuredAt,canConfigure")||v.schoolId!==schoolId||v.canConfigure!==(role==="admin")||typeof v.configured!=="boolean")throw Error("CONFIG_INVALID");
 if(v.configured){
  if(!isUuid(v.configurationId)||!int(v.version,1,2147483647)||!isMode(v.mode)||!timestamp(v.configuredAt))throw Error("CONFIG_INVALID");
 }else if(v.configurationId!==null||v.version!==0||v.mode!==null||v.configuredAt!==null)throw Error("CONFIG_INVALID");
 return v as unknown as R25Config;
}
export type R25HistoryRow={configurationId:string;version:number;mode:R25Mode;actorId:string;reason:string;createdAt:string};
export function parseHistory(v:unknown,current:R25Config):R25HistoryRow[]{
 if(!current.canConfigure||!Array.isArray(v)||v.length>20||!v.every(row=>obj(row)&&keys(row,"configurationId,version,mode,actorId,reason,createdAt")&&isUuid(row.configurationId)&&int(row.version,1,2147483647)&&isMode(row.mode)&&isUuid(row.actorId)&&label(row.reason,1000)&&Array.from(row.reason.trim()).length>=5&&Array.from(row.reason.trim()).length<=500&&timestamp(row.createdAt)))throw Error("HISTORY_INVALID");
 const rows=v as R25HistoryRow[];
 if(!current.configured){if(rows.length)throw Error("CONFIG_CHANGED");return rows;}
 const first=rows[0];
 if(!first||first.configurationId!==current.configurationId||first.version!==current.version||first.mode!==current.mode||first.createdAt!==current.configuredAt||rows.length!==Math.min(20,current.version)||new Set(rows.map(row=>row.configurationId)).size!==rows.length||rows.some((row,i)=>row.version!==current.version-i))throw Error("CONFIG_CHANGED");
 return rows;
}
export function configurationCommand(current:R25Config,mode:unknown,reason:string){
 const why=reason.trim(),n=Array.from(why).length;
 if(!current.canConfigure||!isUuid(current.schoolId)||!int(current.version,0,2147483646)||!isMode(mode)||current.mode===mode||n<5||n>500)throw Error("CONFIG_COMMAND_INVALID");
 return {p_school:current.schoolId,p_expected_version:current.version,p_mode:mode,p_reason:why};
}
export function validateConfigurationWrite(v:unknown,current:R25Config,mode:R25Mode):R25Config{
 const next=parseConfig(v,current.schoolId,"admin");
 if(!next.configured||next.version!==current.version+1||next.mode!==mode||next.configurationId===current.configurationId)throw Error("CONFIG_CHANGED");
 return next;
}
export function sameConfig(a:R25Config,b:R25Config){
 return a.schoolId===b.schoolId&&a.configured===b.configured&&a.configurationId===b.configurationId&&a.version===b.version&&a.mode===b.mode&&a.configuredAt===b.configuredAt&&a.canConfigure===b.canConfigure;
}
export const isDocumentRevision=(v:unknown):v is number=>int(v,1,50);
const approvedRevisionVersion=(revision:unknown,caseVersion:unknown)=>isDocumentRevision(revision)&&caseVersion===3*revision;
export type R25Document={caseId:string;publicationId:string;revision:number;bytes:number;schoolName:string;schoolYearName:string;className:string;periodName:string;studentName:string;publishedAt:string;specimenOnly:true};
export function parseDocuments(v:unknown):R25Document[]{
 if(!Array.isArray(v)||v.length>500||!v.every(d=>obj(d)&&keys(d,"caseId,publicationId,revision,bytes,schoolName,schoolYearName,className,periodName,studentName,publishedAt,specimenOnly")&&isUuid(d.caseId)&&isUuid(d.publicationId)&&isDocumentRevision(d.revision)&&int(d.bytes,500,1048576)&&d.specimenOnly===true&&[d.schoolName,d.schoolYearName,d.className,d.periodName,d.studentName].every(s=>label(s))&&timestamp(d.publishedAt)))throw Error("DOCUMENTS_INVALID");
 const rows=v as R25Document[];
 if(new Set(rows.map(d=>d.publicationId)).size!==rows.length||new Set(rows.map(d=>d.caseId)).size!==rows.length)throw Error("DOCUMENTS_INVALID");
 return rows;
}
export type R25Proof={caseId:string;publicationId:string;revision:number;schoolId:string;schoolYearId:string;classId:string;periodId:string;sourceDigest:string;sha256:string;bytes:number;fingerprint:string;specimenOnly:true};
export function parseProof(v:unknown,doc:R25Document):R25Proof{
 if(!obj(v)||!keys(v,"caseId,publicationId,revision,schoolId,schoolYearId,classId,periodId,sourceDigest,sha256,bytes,fingerprint,specimenOnly")||v.caseId!==doc.caseId||v.publicationId!==doc.publicationId||!isDocumentRevision(doc.revision)||v.revision!==doc.revision||v.bytes!==doc.bytes||v.specimenOnly!==true||![v.schoolId,v.schoolYearId,v.classId,v.periodId].every(isUuid)||![v.sourceDigest,v.sha256,v.fingerprint].every(isHash))throw Error("PROOF_INVALID");
 return v as unknown as R25Proof;
}
export function sameDocument(a:R25Document,b:R25Document){return sameAdminRow(a,b);}
export function sameProof(a:R25Proof,b:R25Proof){return (Object.keys(a) as (keyof R25Proof)[]).every(k=>a[k]===b[k]);}
export function filterDocuments(rows:R25Document[],query:string){
 const terms=query.trim().toLocaleLowerCase("fr-FR").normalize("NFD").replace(/[\u0300-\u036f]/g,"").split(/\s+/).filter(Boolean);
 return rows.filter(d=>{const text=[d.schoolName,d.schoolYearName,d.className,d.periodName,d.studentName,"R"+d.revision,"Révision "+d.revision].join(" ").toLocaleLowerCase("fr-FR").normalize("NFD").replace(/[\u0300-\u036f]/g,"");return terms.every(term=>text.includes(term));});
}
export const formatR25Date=(s:string)=>new Intl.DateTimeFormat("fr-FR",{dateStyle:"medium",timeStyle:"short",timeZone:"Africa/Abidjan"}).format(new Date(s));


// Operator contracts are deliberately independent of family document proofs.
// A nominated roster is returned by SQL; never infer capabilities from roles.
export const R25_OPERATOR_PAGE_SIZE=50;
export const R25_ACTIONS=["publish","authorize","request","finalize","cancel","withdraw"] as const;
export type R25Action=typeof R25_ACTIONS[number];
export type R25OperatorStatus="ready"|"authorized"|"requested"|"cancelled"|"abandoned"|"published"|"withdrawn";
export type R25OperatorEntry={schoolId:string;caseId:string;bindingId:string;mode:R25Mode;configurationVersion:number;caseVersion:number;revision:number;studentName:string;className:string;schoolYearName:string;periodName:string;specimenOnly:true};
export type R25OperatorControls={schoolId:string;caseId:string;bindingId:string;configurationId:string;configurationVersion:number;caseVersion:number;revision:number;mode:R25Mode;status:R25OperatorStatus;latestPendingId:string|null;publicationId:string|null;windowUntil:string|null;pendingUntil:string|null;sha256:string|null;bytes:number|null;specimenOnly:true;capabilities:Record<R25Action,boolean>};
const statuses:readonly R25OperatorStatus[]=["ready","authorized","requested","cancelled","abandoned","published","withdrawn"];
const version=(v:unknown)=>int(v,1,2147483647);
const entryKeys="schoolId,caseId,bindingId,mode,configurationVersion,caseVersion,revision,studentName,className,schoolYearName,periodName,specimenOnly";
export function parseOperatorPage(v:unknown,schoolId:string,after:string|null):R25OperatorEntry[]{
 if(!isUuid(schoolId)||(after!==null&&!isUuid(after))||!Array.isArray(v)||v.length>R25_OPERATOR_PAGE_SIZE||!v.every(x=>obj(x)&&keys(x,entryKeys)&&x.schoolId===schoolId&&isUuid(x.caseId)&&isUuid(x.bindingId)&&isMode(x.mode)&&version(x.configurationVersion)&&approvedRevisionVersion(x.revision,x.caseVersion)&&x.specimenOnly===true&&[x.studentName,x.className,x.schoolYearName,x.periodName].every(s=>label(s))))throw Error("OPERATOR_INVALID");
 const rows=v as R25OperatorEntry[];
 if(rows.some((x,i)=>i>0?x.bindingId<=rows[i-1].bindingId:after!==null&&x.bindingId<=after)||new Set(rows.map(x=>x.caseId+"|"+x.revision)).size!==rows.length)throw Error("OPERATOR_INVALID");
 return rows;
}
export function parseOperatorControls(v:unknown,entry:R25OperatorEntry):R25OperatorControls{
 if(!approvedRevisionVersion(entry.revision,entry.caseVersion)||entry.specimenOnly!==true||!isUuid(entry.schoolId)||!isUuid(entry.caseId)||!isUuid(entry.bindingId)||!isMode(entry.mode)||!version(entry.configurationVersion)||!obj(v)||!keys(v,"schoolId,caseId,bindingId,configurationId,configurationVersion,caseVersion,revision,mode,status,latestPendingId,publicationId,windowUntil,pendingUntil,sha256,bytes,specimenOnly,capabilities")
 ||!isUuid(v.configurationId)||!statuses.includes(v.status as R25OperatorStatus)
 ||!obj(v.capabilities)||!keys(v.capabilities,R25_ACTIONS.join(","))||!R25_ACTIONS.every(a=>typeof (v.capabilities as Record<string,unknown>)[a]==="boolean"))throw Error("OPERATOR_INVALID");
 for(const k of ["schoolId","caseId","bindingId","configurationVersion","caseVersion","revision","mode","specimenOnly"] as const){if(v[k]!==entry[k])throw Error("CONTROLS_CHANGED");}
 if(![v.latestPendingId,v.publicationId].every(x=>x===null||isUuid(x))||![v.windowUntil,v.pendingUntil].every(x=>x===null||timestamp(x)))throw Error("OPERATOR_INVALID");
 if(!((v.sha256===null&&v.bytes===null)||(isHash(v.sha256)&&int(v.bytes,500,1048576))))throw Error("OPERATOR_INVALID");
 const c=v as unknown as R25OperatorControls;
 const terminal=c.status==="published"||c.status==="withdrawn";
 if(terminal!==(c.publicationId!==null)||(c.status==="ready")!==(c.latestPendingId===null))throw Error("OPERATOR_INVALID");
 if(terminal||c.status==="abandoned"){
  if(c.sha256!==null||R25_ACTIONS.some(a=>a!=="withdraw"&&c.capabilities[a]))throw Error("OPERATOR_INVALID");
 }
 const pending=c.status==="authorized"||c.status==="requested",evidence=c.sha256!==null&&c.windowUntil!==null;
 if(pending&&c.pendingUntil===null)throw Error("OPERATOR_INVALID");
 const possible:Record<R25Action,boolean>={
  publish:c.mode==="simplified"&&evidence&&["ready","cancelled","authorized","requested"].includes(c.status),
  authorize:c.mode==="advanced"&&evidence&&["ready","cancelled"].includes(c.status),
  request:c.mode==="advanced"&&evidence&&c.status==="authorized",
  finalize:c.mode==="advanced"&&evidence&&c.status==="requested",
  cancel:pending&&c.windowUntil!==null,
  withdraw:c.status==="published",
 };
 if(R25_ACTIONS.some(a=>c.capabilities[a]&&!possible[a]))throw Error("OPERATOR_INVALID");
 if(c.mode==="advanced"&&R25_ACTIONS.filter(a=>c.capabilities[a]).length>1)throw Error("OPERATOR_INVALID");
 return c;
}
export const operatorActions=(c:R25OperatorControls)=>R25_ACTIONS.filter(a=>c.capabilities[a]===true);
export const operatorStatus=(s:R25OperatorStatus):string=>({ready:"Dossier lié",authorized:"Autorisation enregistrée",requested:"Publication demandée",cancelled:"Autorisation annulée",abandoned:"Circuit abandonné",published:"Spécimen publié",withdrawn:"Spécimen retiré"})[s];
export const actionName=(a:R25Action):string=>({publish:"Publier le bulletin",authorize:"Autoriser la publication",request:"Demander la publication",finalize:"Finaliser la publication",cancel:"Annuler l’autorisation",withdraw:"Retirer le bulletin"})[a];
export const needsOperatorReason=(a:R25Action)=>a==="cancel"||a==="withdraw";
export function sameOperatorControls(a:R25OperatorControls,b:R25OperatorControls){
 return (Object.keys(a) as (keyof R25OperatorControls)[]).every(k=>k==="capabilities"?R25_ACTIONS.every(action=>a.capabilities[action]===b.capabilities[action]):a[k]===b[k]);
}
export function operatorCommand(entry:R25OperatorEntry,controls:R25OperatorControls,action:R25Action,key:string,reason:string){
 const c=parseOperatorControls(controls,entry);
 if(!R25_ACTIONS.includes(action)||!c.capabilities[action]||!isUuid(key))throw Error("OPERATOR_ACTION_DENIED");
 const why=reason.trim(),n=Array.from(why).length,needs=needsOperatorReason(action);
 if(needs?n<5||n>500:n!==0)throw Error("OPERATOR_REASON_INVALID");
 const expected=action==="withdraw"?c.publicationId:c.latestPendingId;
 const common={schoolId:c.schoolId,caseId:c.caseId,bindingId:c.bindingId,action,configurationVersion:c.configurationVersion,caseVersion:c.caseVersion,expectedEventId:expected,operationKey:key};
 if(action==="publish"||action==="finalize"){
  if(!isHash(c.sha256)||action==="finalize"&&!isUuid(expected))throw Error("OPERATOR_INVALID");
  return {kind:"edge" as const,body:{...common,sha256:c.sha256}};
 }
 return {kind:"rpc" as const,body:{p_school:common.schoolId,p_case:common.caseId,p_binding:common.bindingId,p_action:action,p_configuration_version:common.configurationVersion,p_case_version:common.caseVersion,p_expected:expected,p_sha:needs?null:c.sha256,p_key:key,p_reason:needs?why:null}};
}
export type R25OperatorResult={bindingId:string;caseId:string;eventId:string;action:"published"|"authorize"|"request"|"cancel"|"withdrawn";replayed:boolean};
export function parseOperatorResult(v:unknown,entry:R25OperatorEntry,action:R25Action):R25OperatorResult{
 const expected=action==="publish"||action==="finalize"?"published":action==="withdraw"?"withdrawn":action;
 if(!obj(v)||!keys(v,"bindingId,caseId,eventId,action,replayed")||v.bindingId!==entry.bindingId||v.caseId!==entry.caseId||!isUuid(v.eventId)||v.action!==expected||typeof v.replayed!=="boolean"||(v.replayed&&action!=="publish"))throw Error("PUBLICATION_UNCONFIRMED");
 return v as unknown as R25OperatorResult;
}
export function filterOperatorEntries(rows:R25OperatorEntry[],query:string){
 const norm=(s:string)=>s.toLocaleLowerCase("fr-FR").normalize("NFD").replace(/[\u0300-\u036f]/g,"");
 const terms=norm(query.trim()).split(/\s+/).filter(Boolean);
 return rows.filter(row=>terms.every(term=>norm([row.studentName,row.className,row.periodName,row.schoolYearName,modeName(row.mode),"R"+row.revision,"Révision "+row.revision].join(" ")).includes(term)));
}


// The preparation Edge is an independent, nominative approver gate.
// A successful status read is not a storage availability proof.
export type R25PdfStatus={caseId:string;caseVersion:number;artifactId:string|null;visaId:string|null;sha256:string|null;bytes:number|null;specimenOnly:true};
export type R25PdfAction="status"|"prepare"|"preview"|"visa";
export type R25PdfMutation="prepare"|"visa";
export type R25PdfEntry=Omit<Pick<R25OperatorEntry,"schoolId"|"caseId"|"caseVersion"|"revision"|"specimenOnly">,"revision">&{revision:number};
export type R25PdfPanelEntry=R25PdfEntry&Pick<R25OperatorEntry,"studentName"|"className"|"periodName"|"schoolYearName">;
const validPdfEntry=(e:R25PdfEntry)=>isUuid(e.schoolId)&&isUuid(e.caseId)&&int(e.revision,1,50)&&e.caseVersion===3*e.revision&&e.specimenOnly===true;
// Presentation eligibility only. The original JWT and the complete exact
// pedagogical dossier are re-read by the API before all PDF operations.
export function pedPdfEntry(entry:PedEntry,d:PedDetail,selectedRevision:number|null):R25PdfPanelEntry|null{
 const r=d.revision;
 if(selectedRevision!==null||entry.actorRole!=="approver"||d.actorRole!=="approver"||entry.specimenOnly!==true||d.specimenOnly!==true||
 !["schoolId","scopeId","schoolYearId","classId","periodId","studentId"].every(k=>entry[k as keyof PedEntry]===d[k as keyof PedDetail])||
 (entry.caseId!==null&&entry.caseId!==d.caseId)||!d.caseId||d.caseVersion===null||d.caseState!=="approved"||!d.policyReady||d.sourceMatches!==true||!isHash(d.submittedDigest)||d.liveDigest!==d.submittedDigest||
 !r||r.schoolId!==d.schoolId||r.scopeId!==d.scopeId||r.caseId!==d.caseId||r.actorRole!=="approver"||r.caseState!=="approved"||r.caseVersion!==d.caseVersion||r.specimenOnly!==true||
 r.canPrepare||r.reopening?.state==="authorized"||r.selectedRevision!==r.documentRevision||r.selectedDigest!==d.submittedDigest||r.submittedDigest!==d.submittedDigest||r.liveDigest!==d.submittedDigest||r.liveState!=="ready"||!r.sourceMatches)return null;
 const result={schoolId:d.schoolId,caseId:d.caseId,caseVersion:d.caseVersion,revision:r.documentRevision,specimenOnly:true as const,studentName:entry.studentName,className:entry.className,periodName:entry.periodName,schoolYearName:entry.schoolYearName};
 return validPdfEntry(result)?result:null;
}
const pdfStatusKeys="caseId,caseVersion,artifactId,visaId,sha256,bytes,specimenOnly";
export function parsePdfStatus(v:unknown,entry:R25PdfEntry):R25PdfStatus{
 if(!obj(v)||!keys(v,pdfStatusKeys)||!validPdfEntry(entry)||v.caseId!==entry.caseId||v.caseVersion!==entry.caseVersion||v.specimenOnly!==true
 ||!(v.artifactId===null||isUuid(v.artifactId))||!(v.visaId===null||isUuid(v.visaId))
 ||!((v.sha256===null&&v.bytes===null)||(isHash(v.sha256)&&int(v.bytes,500,1048576)))
 ||(v.artifactId!==null&&v.sha256===null)||(v.visaId!==null&&v.artifactId===null))throw Error("PDF_INVALID");
 return {caseId:entry.caseId,caseVersion:entry.caseVersion,artifactId:v.artifactId as string|null,visaId:v.visaId as string|null,sha256:v.sha256 as string|null,bytes:v.bytes as number|null,specimenOnly:true};
}
export function samePdfStatus(a:R25PdfStatus,b:R25PdfStatus){
 return a.caseId===b.caseId&&a.caseVersion===b.caseVersion&&a.artifactId===b.artifactId&&a.visaId===b.visaId&&a.sha256===b.sha256&&a.bytes===b.bytes&&a.specimenOnly===b.specimenOnly;
}
export function pdfPreparationActions(status:R25PdfStatus){
 return {prepare:status.artifactId===null,preview:status.artifactId!==null,visa:status.artifactId!==null&&status.visaId===null};
}
export function pdfPreparationCommand(entry:R25PdfEntry,action:R25PdfAction,status:R25PdfStatus|null=null){
 if(!validPdfEntry(entry)||!["status","prepare","preview","visa"].includes(action))throw Error("PDF_INVALID");
 const common={schoolId:entry.schoolId,caseId:entry.caseId,caseVersion:entry.caseVersion,action};
 if(action==="status")return common;
 const c=parsePdfStatus(status,entry),allowed=pdfPreparationActions(c);
 if(!allowed[action])throw Error("PDF_ACTION_DENIED");
 if(action==="prepare")return common;
 if(!isUuid(c.artifactId)||!isHash(c.sha256)||!int(c.bytes,500,1048576))throw Error("PDF_INVALID");
 return {...common,artifactId:c.artifactId,sha256:c.sha256,bytes:c.bytes};
}
export function parsePdfMutation(v:unknown,entry:R25PdfEntry,current:R25PdfStatus,action:R25PdfMutation):R25PdfStatus{
 const c=parsePdfStatus(current,entry);
 pdfPreparationCommand(entry,action,c);
 if(!obj(v)||!keys(v,pdfStatusKeys+",action,replayed")||v.action!==(action==="prepare"?"register":"visa")||typeof v.replayed!=="boolean")throw Error("PDF_RESULT_UNCONFIRMED");
 const {action:_action,replayed:_replayed,...status}=v;
 // Access both fields above, but do not retain the mutable transport flags.
 void _action;void _replayed;
 const result=parsePdfStatus(status,entry);
 if(!result.artifactId||(c.sha256!==null&&(c.sha256!==result.sha256||c.bytes!==result.bytes))||(action==="visa"&&(result.artifactId!==c.artifactId||result.visaId===null)))throw Error("PDF_RESULT_UNCONFIRMED");
 return result;
}
export function mayConfirmPdfVisa(status:R25PdfStatus|null,preview:R25PdfStatus|null,opened:boolean,reviewed:boolean){
 return !!status&&!!preview&&opened&&reviewed&&pdfPreparationActions(status).visa&&samePdfStatus(status,preview);
}


// Super Admin administration: read-only shortlists and exact lifecycle commands.
// Only server transactions confer permissions; client checks are defense in depth.
export type R25AdminSchool={id:string;code:string;name:string;status:"active"|"suspended"};
export type R25AdminContext={schoolId:string;curriculumId:string;configurationVersion:number;schoolYearId:string;classId:string;periodId:string;principalId:string;teacherId:string;teacherName:string;schoolYearName:string;className:string;periodName:string;subjectCount:number;specimenOnly:true};
export type R25AdminStudent={schoolId:string;curriculumId:string;principalId:string;studentId:string;studentName:string;specimenOnly:true};
export type R25AdminStaff={schoolId:string;userId:string;name:string;specimenOnly:true};
export type R25AdminCaseState="submitted"|"approved"|"correction_requested"|"refused"|null;
export type R25AdminScope={schoolId:string;scopeId:string;configurationId:string;configurationVersion:number;mode:R25Mode;schoolYearId:string;classId:string;periodId:string;studentId:string;principalId:string;teacherId:string;approverId:string;studentName:string|null;className:string|null;periodName:string|null;schoolYearName:string|null;validUntil:string;scopeValid:boolean;policyId:string|null;caseId:string|null;caseVersion:number|null;caseState:R25AdminCaseState;specimenOnly:true};
export type R25AdminCircuit={reopeningCount?:number;reopenedRevision?:number|null;schoolId:string;scopeId:string;configurationVersion:number;mode:R25Mode;scopeValid:boolean;closed:boolean;validUntil:string;studentId:string;approverId:string;caseId:string|null;caseVersion:number|null;caseState:R25AdminCaseState;bindingId:string|null;authorizerId:string|null;publisherId:string|null;windowUntil:string|null;latestPendingId:string|null;latestPendingAction:"authorize"|"request"|"cancel"|"abandon"|null;latestFinalId:string|null;latestFinalAction:"published"|"withdrawn"|null;specimenOnly:true};
export type R25AdminRecipient={schoolId:string;bindingId:string;recipientId:string;role:"student"|"parent";parentLinkId:string|null;recipientName:string;specimenOnly:true};
export type R25AdminGrant={grantId:string;bindingId:string;recipientId:string;recipientName:string|null;role:"student"|"parent";parentLinkId:string|null;validUntil:string;revokedAt:string|null;specimenOnly:true};
export type R25AdminLists={context_options:R25AdminContext;student_options:R25AdminStudent;staff_options:R25AdminStaff;scope_list:R25AdminScope;recipient_options:R25AdminRecipient;family_list:R25AdminGrant};
export type R25AdminListKind=keyof R25AdminLists;
export type R25AdminListContext={schoolId:string;configurationVersion?:number;curriculumId?:string;principalId?:string;bindingId?:string;studentId?:string};
const adminFail=()=>{throw Error("ADMIN_INVALID");};
const nullId=(x:unknown)=>x===null||isUuid(x);
const nullDate=(x:unknown)=>x===null||timestamp(x);
const nullableLabel=(x:unknown)=>x===null||typeof x==="string"&&x.length<=300;
const adminIds=(...xs:unknown[])=>xs.every(isUuid);
// This circuit records three events per submitted document revision. The
// approved/returned/refused states end the review of that revision.
// The server remains the authority.
export function adminDocumentRevision(v:{caseId:unknown;caseVersion:unknown;caseState:unknown}):number|null{
 if(!isUuid(v.caseId)||!int(v.caseVersion,2,150))return null;
 const n=v.caseVersion;
 if(v.caseState==="submitted")return n%3===2?(n+1)/3:null;
 return (v.caseState==="approved"||v.caseState==="correction_requested"||v.caseState==="refused")&&n%3===0?n/3:null;
}
const adminCase=(v:Record<string,unknown>)=>v.caseId===null?v.caseVersion===null&&v.caseState===null:adminDocumentRevision({caseId:v.caseId,caseVersion:v.caseVersion,caseState:v.caseState})!==null;
export function adminRevisionLabel(v:Pick<R25AdminScope,"caseId"|"caseVersion"|"caseState">){
 const revision=adminDocumentRevision(v);return revision===null?"Aucune révision soumise":"R"+revision+" / V"+v.caseVersion;
}
const adminFamily=(v:Record<string,unknown>,studentId:string|undefined)=>v.role==="student"?v.recipientId===studentId&&v.parentLinkId===null:v.role==="parent"&&v.recipientId!==studentId&&isUuid(v.parentLinkId);
export const R25_ADMIN_PAGE_SIZE=50;
export const R25_ADMIN_LIST_MAX=500;
const adminCursorKeys:Record<R25AdminListKind,string>={context_options:"curriculumId",student_options:"studentId",staff_options:"userId",scope_list:"scopeId",recipient_options:"recipientId",family_list:"grantId"};
export function adminCursor<K extends R25AdminListKind>(kind:K,row:R25AdminLists[K]){
 const value=(row as unknown as Record<string,unknown>)[adminCursorKeys[kind]];
 if(!isUuid(value))throw Error("ADMIN_INVALID");return value;
}
export function parseAdminSchools(v:unknown):R25AdminSchool[]{
 if(!Array.isArray(v)||v.length>=1000||!v.every(x=>obj(x)&&keys(x,"id,code,name,status")&&isUuid(x.id)&&label(x.code,80)&&label(x.name)&&(x.status==="active"||x.status==="suspended"))||new Set(v.map(x=>x.id)).size!==v.length)throw Error("ADMIN_INVALID");
 return v;
}
export function parseAdminPage<K extends R25AdminListKind>(kind:K,raw:unknown,ctx:R25AdminListContext,after:string|null):R25AdminLists[K][]{
 if(!isUuid(ctx.schoolId)||(after!==null&&!isUuid(after))||!Array.isArray(raw)||raw.length>R25_ADMIN_PAGE_SIZE)throw Error("ADMIN_INVALID");
 for(const v of raw){
  if(!obj(v)||v.specimenOnly!==true||kind!=="family_list"&&v.schoolId!==ctx.schoolId)throw Error("ADMIN_INVALID");
  let valid=false;
  switch(kind){
   case "context_options":
    valid=keys(v,"schoolId,curriculumId,configurationVersion,schoolYearId,classId,periodId,principalId,teacherId,teacherName,schoolYearName,className,periodName,subjectCount,specimenOnly")&&v.configurationVersion===ctx.configurationVersion&&version(v.configurationVersion)&&adminIds(v.curriculumId,v.schoolYearId,v.classId,v.periodId,v.principalId,v.teacherId)&&[v.teacherName,v.schoolYearName,v.className,v.periodName].every(x=>label(x))&&int(v.subjectCount,1,2);break;
   case "student_options":
    valid=keys(v,"schoolId,curriculumId,principalId,studentId,studentName,specimenOnly")&&v.curriculumId===ctx.curriculumId&&v.principalId===ctx.principalId&&adminIds(v.curriculumId,v.principalId,v.studentId)&&label(v.studentName);break;
   case "staff_options":
    valid=keys(v,"schoolId,userId,name,specimenOnly")&&isUuid(v.userId)&&label(v.name);break;
   case "scope_list":
    valid=keys(v,"schoolId,scopeId,configurationId,configurationVersion,mode,schoolYearId,classId,periodId,studentId,principalId,teacherId,approverId,studentName,className,periodName,schoolYearName,validUntil,scopeValid,policyId,caseId,caseVersion,caseState,specimenOnly")&&adminIds(v.scopeId,v.configurationId,v.schoolYearId,v.classId,v.periodId,v.studentId,v.principalId,v.teacherId,v.approverId)&&version(v.configurationVersion)&&isMode(v.mode)&&[v.studentName,v.className,v.periodName,v.schoolYearName].every(nullableLabel)&&timestamp(v.validUntil)&&typeof v.scopeValid==="boolean"&&nullId(v.policyId)&&adminCase(v);break;
   case "recipient_options":
    valid=keys(v,"schoolId,bindingId,recipientId,role,parentLinkId,recipientName,specimenOnly")&&v.bindingId===ctx.bindingId&&adminIds(v.bindingId,v.recipientId,ctx.studentId)&&adminFamily(v,ctx.studentId)&&label(v.recipientName);break;
   case "family_list":
    valid=keys(v,"grantId,bindingId,recipientId,recipientName,role,parentLinkId,validUntil,revokedAt,specimenOnly")&&v.bindingId===ctx.bindingId&&adminIds(v.grantId,v.bindingId,v.recipientId,ctx.studentId)&&adminFamily(v,ctx.studentId)&&nullableLabel(v.recipientName)&&timestamp(v.validUntil)&&nullDate(v.revokedAt);break;
  }
  if(!valid)adminFail();
 }
 const rows=raw as R25AdminLists[K][];
 let previous=after;
 for(const row of rows){const cursor=adminCursor(kind,row);if(previous!==null&&cursor<=previous)adminFail();previous=cursor;}
 return rows;
}
export function parseAdminCircuit(raw:unknown,scope:R25AdminScope):R25AdminCircuit{
 if(!obj(raw)||!keys(raw,"schoolId,scopeId,configurationVersion,mode,scopeValid,closed,validUntil,studentId,approverId,caseId,caseVersion,caseState,bindingId,authorizerId,publisherId,windowUntil,latestPendingId,latestPendingAction,latestFinalId,latestFinalAction,specimenOnly"+(Object.prototype.hasOwnProperty.call(raw,"reopeningCount")?",reopeningCount,reopenedRevision":""))||raw.specimenOnly!==true)throw Error("ADMIN_INVALID");
 for(const k of ["schoolId","scopeId","configurationVersion","mode","validUntil","studentId","approverId","caseId","caseVersion","caseState"] as const)if(raw[k]!==scope[k])throw Error("CONTROLS_CHANGED");
 if(typeof raw.scopeValid!=="boolean"||typeof raw.closed!=="boolean"||!adminCase(raw)||![raw.bindingId,raw.authorizerId,raw.publisherId,raw.latestPendingId,raw.latestFinalId].every(nullId)||!nullDate(raw.windowUntil)||![null,"authorize","request","cancel","abandon"].includes(raw.latestPendingAction as string|null)||![null,"published","withdrawn"].includes(raw.latestFinalAction as string|null))throw Error("ADMIN_INVALID");
 if((raw.latestPendingId===null)!==(raw.latestPendingAction===null)||(raw.latestFinalId===null)!==(raw.latestFinalAction===null))throw Error("ADMIN_INVALID");
 if(raw.bindingId===null){if([raw.authorizerId,raw.publisherId,raw.windowUntil,raw.latestPendingId,raw.latestFinalId].some(v=>v!==null))throw Error("ADMIN_INVALID");}
 else{
  if(raw.caseState!=="approved"||!isUuid(raw.authorizerId)||!isUuid(raw.publisherId)||!timestamp(raw.windowUntil))throw Error("ADMIN_INVALID");
  if(raw.mode==="simplified"?raw.approverId!==raw.authorizerId||raw.approverId!==raw.publisherId:new Set([raw.approverId,raw.authorizerId,raw.publisherId]).size!==3)throw Error("ADMIN_INVALID");
 }
 if(raw.latestFinalId!==null&&raw.latestPendingAction!=="request")throw Error("ADMIN_INVALID");
 if(Object.prototype.hasOwnProperty.call(raw,"reopeningCount")){
  const revision=raw.caseVersion===null?0:Math.ceil(Number(raw.caseVersion)/3);
  if(!int(raw.reopeningCount,0,Math.min(49,revision))||(raw.reopenedRevision!==null&&(!int(raw.reopenedRevision,1,49)||raw.caseState!=="approved"||raw.reopenedRevision!==revision||raw.reopeningCount===0||raw.latestFinalAction==="published"||(raw.bindingId!==null&&raw.latestFinalAction!=="withdrawn"&&raw.latestPendingAction!=="abandon"))))throw Error("ADMIN_INVALID");
 }
 return raw as unknown as R25AdminCircuit;
}
export function sameAdminRow(a:object,b:object){
 const x=a as Record<string,unknown>,y=b as Record<string,unknown>;
 return Object.keys(x).length===Object.keys(y).length&&Object.keys(x).every(k=>x[k]===y[k]);
}
export function adminCircuitActions(c:R25AdminCircuit,active:boolean){
 const terminal=c.latestFinalAction==="withdrawn"||c.latestPendingAction==="abandon";
 const approved=c.caseState==="approved"&&adminDocumentRevision(c)!==null;
 return {
  bind:active&&!c.closed&&c.scopeValid&&approved&&c.bindingId===null&&c.reopenedRevision==null,
  grant:active&&!c.closed&&c.scopeValid&&approved&&c.bindingId!==null&&!terminal&&c.reopenedRevision==null,
  abandon:active&&!c.closed&&c.bindingId!==null&&c.latestFinalId===null&&!terminal,
  withdraw:c.bindingId!==null&&c.latestFinalAction==="published",
  close:active&&!c.closed&&(c.bindingId===null||terminal),
 };
}
type AdminScoped={scope:R25AdminScope;circuit:R25AdminCircuit;school:R25AdminSchool};
export type R25AdminPlan=
 |{kind:"open_scope";school:R25AdminSchool;config:R25Config;context:R25AdminContext;student:R25AdminStudent;approver:R25AdminStaff}
 |(AdminScoped&{kind:"bind_open";authorizer:R25AdminStaff;publisher:R25AdminStaff})
 |(AdminScoped&{kind:"family_grant";recipient:R25AdminRecipient})
 |(AdminScoped&{kind:"family_revoke";grant:R25AdminGrant})
 |(AdminScoped&{kind:"abandon"|"close_scope"|"emergency_withdraw"});
export function adminCommand(plan:R25AdminPlan,reason:string,days:number,key:string):{endpoint:R25AdminPlan["kind"];body:Record<string,unknown>}{
 const why=reason.trim(),count=Array.from(why).length,school=plan.school.id,active=plan.school.status==="active";
 if(!isUuid(school)||count<5||count>500||!isUuid(key))throw Error("ADMIN_COMMAND_INVALID");
 if(["open_scope","bind_open","family_grant"].includes(plan.kind)&&!int(days,1,7))throw Error("ADMIN_COMMAND_INVALID");
 const base={p_school:school,p_reason:why};
 if(plan.kind==="open_scope"){
  const {config,context,student,approver}=plan;
  if(!active||!config.configured||!config.canConfigure||!isMode(config.mode)||config.schoolId!==school||!version(config.version)||context.configurationVersion!==config.version||[context.schoolId,student.schoolId,approver.schoolId].some(x=>x!==school)||student.curriculumId!==context.curriculumId||student.principalId!==context.principalId||!adminIds(context.periodId,context.classId,context.principalId,context.teacherId,student.studentId,approver.userId)||approver.userId===context.teacherId)throw Error("ADMIN_COMMAND_INVALID");
  return {endpoint:plan.kind,body:{...base,p_period:context.periodId,p_class:context.classId,p_student:student.studentId,p_principal:context.principalId,p_approver:approver.userId,p_configuration_version:config.version,p_days:days}};
 }
 const {scope,circuit}=plan,c=parseAdminCircuit(circuit,scope),actions=adminCircuitActions(c,active);
 if(scope.schoolId!==school)throw Error("ADMIN_COMMAND_INVALID");
 switch(plan.kind){
  case "bind_open":{
   const a=plan.authorizer,p=plan.publisher;
   if(!actions.bind||!scope.policyId||!adminIds(c.caseId,a.userId,p.userId)||a.schoolId!==school||p.schoolId!==school||[a.userId,p.userId].includes(scope.teacherId)||(c.mode==="simplified"?a.userId!==c.approverId||p.userId!==c.approverId:new Set([c.approverId,a.userId,p.userId]).size!==3))throw Error("ADMIN_COMMAND_INVALID");
   return {endpoint:plan.kind,body:{...base,p_scope:c.scopeId,p_case:c.caseId,p_case_version:c.caseVersion,p_configuration_version:c.configurationVersion,p_authorizer:a.userId,p_publisher:p.userId,p_days:days}};
  }
  case "family_grant":{
   const v=plan.recipient;
   if(!actions.grant||v.schoolId!==school||v.bindingId!==c.bindingId||!adminIds(v.recipientId,c.bindingId)||!adminFamily(v as unknown as Record<string,unknown>,c.studentId))throw Error("ADMIN_COMMAND_INVALID");
   return {endpoint:plan.kind,body:{...base,p_binding:c.bindingId,p_recipient:v.recipientId,p_role:v.role,p_link:v.parentLinkId,p_days:days}};
  }
  case "family_revoke":
   if(!c.bindingId||plan.grant.bindingId!==c.bindingId||plan.grant.revokedAt!==null||!isUuid(plan.grant.grantId))throw Error("ADMIN_COMMAND_INVALID");
   return {endpoint:plan.kind,body:{...base,p_grant:plan.grant.grantId}};
  case "close_scope":
   if(!actions.close)throw Error("ADMIN_COMMAND_INVALID");
   return {endpoint:plan.kind,body:{...base,p_scope:c.scopeId}};
  case "abandon":
  case "emergency_withdraw":
   if(!(plan.kind==="abandon"?actions.abandon:actions.withdraw)||!adminIds(c.caseId,c.bindingId))throw Error("ADMIN_COMMAND_INVALID");
   return {endpoint:plan.kind,body:{...base,p_case:c.caseId,p_binding:c.bindingId,p_expected:plan.kind==="abandon"?c.latestPendingId:c.latestFinalId,p_key:key}};
 }
}
export function parseAdminMutation(raw:unknown,plan:R25AdminPlan){
 if(!obj(raw))throw Error("ADMIN_UNCONFIRMED");
 let valid=false;
 switch(plan.kind){
  case "open_scope":valid=keys(raw,"schoolId,scopeId,policyId,configurationVersion,validUntil,specimenOnly")&&raw.schoolId===plan.school.id&&raw.configurationVersion===plan.config.version&&adminIds(raw.scopeId,raw.policyId)&&timestamp(raw.validUntil)&&raw.specimenOnly===true;break;
  case "bind_open":valid=keys(raw,"schoolId,scopeId,caseId,bindingId,caseVersion,configurationVersion,windowUntil,specimenOnly")&&raw.schoolId===plan.school.id&&raw.scopeId===plan.circuit.scopeId&&raw.caseId===plan.circuit.caseId&&raw.caseVersion===plan.circuit.caseVersion&&raw.configurationVersion===plan.circuit.configurationVersion&&isUuid(raw.bindingId)&&timestamp(raw.windowUntil)&&raw.specimenOnly===true;break;
  case "family_grant":valid=keys(raw,"grantId,bindingId,recipientId,role,validUntil,specimenOnly")&&raw.bindingId===plan.circuit.bindingId&&raw.recipientId===plan.recipient.recipientId&&raw.role===plan.recipient.role&&isUuid(raw.grantId)&&timestamp(raw.validUntil)&&raw.specimenOnly===true;break;
  case "family_revoke":valid=keys(raw,"revoked,replayed,grantId")&&raw.revoked===true&&raw.grantId===plan.grant.grantId&&typeof raw.replayed==="boolean";break;
  case "close_scope":valid=keys(raw,"closed,replayed,scopeId")&&raw.closed===true&&raw.scopeId===plan.scope.scopeId&&typeof raw.replayed==="boolean";break;
  case "abandon":
  case "emergency_withdraw":valid=keys(raw,"bindingId,caseId,eventId,action,replayed")&&raw.bindingId===plan.circuit.bindingId&&raw.caseId===plan.circuit.caseId&&isUuid(raw.eventId)&&raw.action===(plan.kind==="abandon"?"abandon":"withdrawn")&&typeof raw.replayed==="boolean";break;
 }
 if(!valid)throw Error("ADMIN_UNCONFIRMED");
}
