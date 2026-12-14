// Strict synthetic adapter. Actual UI parsers and command builders are
// retained; no credentials, fetch, Supabase project, or persistent state.
import {accounts,id} from "./fixtureAuth.jsx";
import {allowedR25Viewer,parseSchools,parseConfig,parseHistory,configurationCommand,validateConfigurationWrite,sameConfig,parseAdminSchools,parseAdminPage,parseAdminCircuit,adminCommand,parseAdminMutation,sameAdminRow} from "@/features/official-documents/lib/r25PublicationUiModel";
const origin="http://127.0.0.1:5177",date="2026-12-21T12:00:00Z",now="2026-12-14T12:00:00Z";
const copy=v=>structuredClone(v),deny=()=>{throw Error("CONTROLS_CHANGED");};
const other={id:id(2),code:"QA-B",name:"École fictive secondaire",status:"active"};
const base={id:id(1),name:"Collège fictif SCHOOLNET",code:"QA-A",status:"active"};
const context={schoolId:base.id,curriculumId:id(3),configurationVersion:1,schoolYearId:id(4),classId:id(5),periodId:id(6),principalId:id(7),teacherId:id(8),teacherName:"Professeur fictif",schoolYearName:"2026-2027",className:"6e A",periodName:"Trimestre 1",subjectCount:1,specimenOnly:true};
const student={schoolId:base.id,curriculumId:context.curriculumId,principalId:context.principalId,studentId:id(9),studentName:"Élève fictif",specimenOnly:true};
const staff=[{schoolId:base.id,userId:id(10),name:"Approbateur fictif",specimenOnly:true},{schoolId:base.id,userId:id(20),name:"Autorisateur fictif",specimenOnly:true},{schoolId:base.id,userId:id(21),name:"Responsable publication fictif",specimenOnly:true}];
const makeConfig=(school,mode)=>({schoolId:school.id,configured:mode!==null,configurationId:mode===null?null:id(22),version:mode===null?0:1,mode,configuredAt:mode===null?null:now,canConfigure:true});
const toHistory=(config,reason)=>({configurationId:config.configurationId,version:config.version,mode:config.mode,actorId:accounts.admin.id,reason,createdAt:config.configuredAt});
const makeScope=(mode,version)=>({schoolId:base.id,scopeId:id(11),configurationId:id(22),configurationVersion:1,mode,schoolYearId:context.schoolYearId,classId:context.classId,periodId:context.periodId,studentId:student.studentId,principalId:context.principalId,teacherId:context.teacherId,approverId:staff[0].userId,studentName:student.studentName,className:context.className,periodName:context.periodName,schoolYearName:context.schoolYearName,validUntil:date,scopeValid:true,policyId:id(12),caseId:version===null?null:id(13),caseVersion:version,caseState:version===null?null:"approved",specimenOnly:true});
const makeCircuit=(scope)=>({schoolId:scope.schoolId,scopeId:scope.scopeId,configurationVersion:scope.configurationVersion,mode:scope.mode,scopeValid:scope.scopeValid,closed:false,validUntil:scope.validUntil,studentId:scope.studentId,approverId:scope.approverId,caseId:scope.caseId,caseVersion:scope.caseVersion,caseState:scope.caseState,bindingId:null,authorizerId:null,publisherId:null,windowUntil:null,latestPendingId:null,latestPendingAction:null,latestFinalId:null,latestFinalAction:null,reopeningCount:scope.caseVersion===6?1:0,reopenedRevision:null,specimenOnly:true});
let state;
export function resetAdminFixture(scenario){
 if(!["open","simplified","advanced","reopened","suspended","stale","config"].includes(scenario))throw Error("FIXTURE_UNKNOWN");
 const mode=scenario==="config"?null:scenario==="advanced"?"advanced":"simplified";
 const school={...base,status:scenario==="suspended"?"suspended":"active"};
 const config=makeConfig(school,mode);
 const scope=["open","config"].includes(scenario)?null:makeScope(mode,mode==="advanced"?6:3);
 state={scenario,school,config,history:mode===null?[]:[toHistory(config,"Configuration fictive initiale")],scope,circuit:scope?makeCircuit(scope):null,grants:[],writes:[],next:100};
 if(["reopened","suspended","stale"].includes(scenario)){
  Object.assign(state.circuit,{bindingId:id(14),authorizerId:staff[0].userId,publisherId:staff[0].userId,windowUntil:date});
  if(scenario!=="stale"){
   Object.assign(state.circuit,{latestPendingId:id(15),latestPendingAction:"request",latestFinalId:id(16),latestFinalAction:scenario==="reopened"?"withdrawn":"published"});
   if(scenario==="reopened")Object.assign(state.circuit,{reopeningCount:1,reopenedRevision:1});
   const parent=recipients(state.circuit)[1];
   state.grants=[{grantId:id(19),bindingId:parent.bindingId,recipientId:parent.recipientId,recipientName:parent.recipientName,role:parent.role,parentLinkId:parent.parentLinkId,validUntil:date,revokedAt:null,specimenOnly:true}];
  }
 }
}
export const adminAudit=()=>copy({writes:state.writes,scope:state.scope,circuit:state.circuit,grants:state.grants,config:state.config});
export function concurrentFixtureEvent(){
 if(state.scenario!=="stale"||state.circuit.latestFinalId!==null)deny();
 Object.assign(state.circuit,{latestPendingId:id(15),latestPendingAction:"request",latestFinalId:id(16),latestFinalAction:"published"});
}
export function canOpenR25Ui(viewer,role){
 return import.meta.env.DEV&&location.origin===origin&&allowedR25Viewer(viewer,role)&&role==="admin"&&viewer.id===accounts.admin.id;
}
function requireAdmin(viewer,signal){if(signal.aborted)throw Error("SESSION_CHANGED");if(!canOpenR25Ui(viewer,"admin"))throw Error("UNAVAILABLE");}
const same=(a,b)=>!!a&&!!b&&sameAdminRow(a,b);
function checkSchool(school){if(![state.school.id,other.id].includes(school))deny();}
function configured(school){checkSchool(school);return school===state.school.id?state.config:makeConfig(other,null);}
function rows(kind,data,ctx){return parseAdminPage(kind,copy(data),ctx,null);}
function recipients(c){return [{schoolId:c.schoolId,bindingId:c.bindingId,recipientId:student.studentId,role:"student",parentLinkId:null,recipientName:student.studentName,specimenOnly:true},{schoolId:c.schoolId,bindingId:c.bindingId,recipientId:id(17),role:"parent",parentLinkId:id(18),recipientName:"Parent fictif",specimenOnly:true}];}
function familyContext(c){return {schoolId:c.schoolId,bindingId:c.bindingId,studentId:c.studentId};}
function available(c){return recipients(c).filter(r=>!state.grants.some(g=>g.bindingId===c.bindingId&&g.recipientId===r.recipientId));}
function write(command){state.writes.push(copy(command));}
const newId=()=>id(state.next++);
export async function readR25AdminSchools(v,s){requireAdmin(v,s);return parseAdminSchools(copy([state.school,other]));}
export async function readR25Schools(v,role,s){requireAdmin(v,s);if(role!=="admin")deny();return parseSchools(copy([state.school,other].filter(x=>x.status==="active")));}
export async function readR25Config(v,role,schoolId,s){requireAdmin(v,s);if(role!=="admin")deny();const config=parseConfig(copy(configured(schoolId)),schoolId,role);return {config,history:parseHistory(copy(schoolId===state.school.id?state.history:[]),config)};}
export async function saveR25Config(v,current,mode,reason,s){
 requireAdmin(v,s);const body=configurationCommand(current,mode,reason);
 if(!sameConfig(current,state.config)||current.schoolId!==state.school.id)deny();
 if(state.scope&&!state.circuit.closed)throw Error("R25_PED_ACTIVE_SCOPE");
 const next=validateConfigurationWrite({...state.config,configured:true,configurationId:newId(),version:current.version+1,mode,configuredAt:now},current,mode);
 state.config=next;state.history.unshift(toHistory(next,body.p_reason));write({endpoint:"configure",body});return copy(next);
}
export async function readR25AdminScopes(v,schoolId,s){requireAdmin(v,s);checkSchool(schoolId);return rows("scope_list",state.scope&&schoolId===state.school.id?[state.scope]:[],{schoolId});}
export async function readR25AdminStaff(v,schoolId,s){requireAdmin(v,s);checkSchool(schoolId);return rows("staff_options",schoolId===state.school.id?staff:[],{schoolId});}
export async function readR25AdminOpening(v,school,s){
 requireAdmin(v,s);if(school.status!=="active")deny();const config=parseConfig(copy(configured(school.id)),school.id,"admin");
 const contexts=config.configured&&school.id===state.school.id&&!state.scope?rows("context_options",[{...context,configurationVersion:config.version}],{schoolId:school.id,configurationVersion:config.version}):[];
 return {config,contexts,staff:contexts.length?await readR25AdminStaff(v,school.id,s):[]};
}
export async function readR25AdminStudents(v,c,s){
 requireAdmin(v,s);if(c.schoolId!==state.school.id||c.curriculumId!==context.curriculumId||state.scope)deny();
 return rows("student_options",[student],{schoolId:c.schoolId,curriculumId:c.curriculumId,principalId:c.principalId});
}
export async function readR25AdminCircuit(v,scope,s){
 requireAdmin(v,s);if(!same(scope,state.scope))deny();return parseAdminCircuit(copy(state.circuit),scope);
}
export async function readR25AdminRecipients(v,c,s){requireAdmin(v,s);if(!same(c,state.circuit)||!c.bindingId)deny();return rows("recipient_options",available(c),familyContext(c));}
export async function readR25AdminGrants(v,c,s){requireAdmin(v,s);if(!same(c,state.circuit)||!c.bindingId)deny();return rows("family_list",state.grants,familyContext(c));}
export async function executeR25Admin(v,plan,reason,days,key,s){
 requireAdmin(v,s);const command=adminCommand(plan,reason,days,key),body=command.body,kind=command.endpoint;
 if(!same(plan.school,state.school))deny();let result;
 if(kind==="open_scope"){
  if(state.scope||!sameConfig(plan.config,state.config)||!same(plan.context,{...context,configurationVersion:state.config.version})||!same(plan.student,student)||!staff.some(x=>same(x,plan.approver)))deny();
  const scope=makeScope(state.config.mode,null);Object.assign(scope,{configurationId:state.config.configurationId,configurationVersion:state.config.version,approverId:plan.approver.userId});state.scope=scope;state.circuit=makeCircuit(scope);
  result={schoolId:scope.schoolId,scopeId:scope.scopeId,policyId:scope.policyId,configurationVersion:scope.configurationVersion,validUntil:scope.validUntil,specimenOnly:true};
 }else{
  const c=state.circuit;if(!same(plan.scope,state.scope)||!same(plan.circuit,c))deny();
  if(kind==="bind_open"){
   if(!staff.some(x=>same(x,plan.authorizer))||!staff.some(x=>same(x,plan.publisher)))deny();
   Object.assign(c,{bindingId:newId(),authorizerId:body.p_authorizer,publisherId:body.p_publisher,windowUntil:date});
   result={schoolId:c.schoolId,scopeId:c.scopeId,caseId:c.caseId,bindingId:c.bindingId,caseVersion:c.caseVersion,configurationVersion:c.configurationVersion,windowUntil:c.windowUntil,specimenOnly:true};
  }else if(kind==="family_grant"){
   if(!available(c).some(x=>same(x,plan.recipient)))deny();
   const r=plan.recipient,g={grantId:newId(),bindingId:c.bindingId,recipientId:r.recipientId,recipientName:r.recipientName,role:r.role,parentLinkId:r.parentLinkId,validUntil:date,revokedAt:null,specimenOnly:true};
   state.grants.push(g);result={grantId:g.grantId,bindingId:g.bindingId,recipientId:g.recipientId,role:g.role,validUntil:g.validUntil,specimenOnly:true};
  }else if(kind==="family_revoke"){
   const g=state.grants.find(x=>same(x,plan.grant));if(!g)deny();g.revokedAt=now;result={revoked:true,replayed:false,grantId:g.grantId};
  }else if(kind==="close_scope"){
   c.closed=true;c.scopeValid=false;state.scope.scopeValid=false;result={closed:true,replayed:false,scopeId:c.scopeId};
  }else if(kind==="abandon"||kind==="emergency_withdraw"){
   const eventId=newId();if(kind==="abandon")Object.assign(c,{latestPendingId:eventId,latestPendingAction:"abandon"});else Object.assign(c,{latestFinalId:eventId,latestFinalAction:"withdrawn"});
   result={bindingId:c.bindingId,caseId:c.caseId,eventId,action:kind==="abandon"?"abandon":"withdrawn",replayed:false};
  }else deny();
 }
 parseAdminMutation(result,plan);write(command);return copy(result);
}
export function r25UiError(e){
 if(e?.message==="R25_PED_ACTIVE_SCOPE")return "Un circuit est encore ouvert. Son retrait ou son abandon, puis sa clôture, sont nécessaires avant le changement de mode.";
 if(e?.message==="CONTROLS_CHANGED")return "La configuration ou les droits ont changé. Actualisez les informations avant de continuer.";
 if(e?.message==="SESSION_CHANGED")return "La session a changé. Reconnectez-vous ou actualisez la page.";
 return "Ce service R2.5 n’est pas encore disponible.";
}
export const r25AdminError=r25UiError;
resetAdminFixture("open");
