import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {parseAdminSchools,parseAdminPage,parseAdminCircuit,adminCircuitActions,adminCommand,parseAdminMutation,sameAdminRow,adminDocumentRevision,adminRevisionLabel} from "../../src/features/official-documents/lib/r25PublicationUiModel.ts";
const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0"),date="2026-12-10T12:00:00+00:00";
const school={id:id(1),name:"École fictive",code:"QA",status:"active"},config={schoolId:school.id,configured:true,configurationId:id(2),version:1,mode:"simplified",configuredAt:date,canConfigure:true};
const context={schoolId:school.id,curriculumId:id(3),configurationVersion:1,schoolYearId:id(4),classId:id(5),periodId:id(6),principalId:id(7),teacherId:id(8),teacherName:"Professeur fictif",schoolYearName:"2026-2027",className:"6e A",periodName:"Trimestre 1",subjectCount:1,specimenOnly:true};
const student={schoolId:school.id,curriculumId:context.curriculumId,principalId:context.principalId,studentId:id(9),studentName:"Élève fictif",specimenOnly:true},staff={schoolId:school.id,userId:id(10),name:"Approbateur fictif",specimenOnly:true};
const scope={schoolId:school.id,scopeId:id(11),configurationId:config.configurationId,configurationVersion:1,mode:"simplified",schoolYearId:context.schoolYearId,classId:context.classId,periodId:context.periodId,studentId:student.studentId,principalId:context.principalId,teacherId:context.teacherId,approverId:staff.userId,studentName:student.studentName,className:context.className,periodName:context.periodName,schoolYearName:context.schoolYearName,validUntil:date,scopeValid:true,policyId:id(12),caseId:id(13),caseVersion:3,caseState:"approved",specimenOnly:true};
const circuit={schoolId:school.id,scopeId:scope.scopeId,configurationVersion:1,mode:"simplified",scopeValid:true,closed:false,validUntil:date,studentId:student.studentId,approverId:staff.userId,caseId:scope.caseId,caseVersion:3,caseState:"approved",bindingId:null,authorizerId:null,publisherId:null,windowUntil:null,latestPendingId:null,latestPendingAction:null,latestFinalId:null,latestFinalAction:null,specimenOnly:true};
const linked={...circuit,bindingId:id(14),authorizerId:staff.userId,publisherId:staff.userId,windowUntil:date};
const published={...linked,latestPendingId:id(15),latestPendingAction:"request",latestFinalId:id(16),latestFinalAction:"published"};
const recipient={schoolId:school.id,bindingId:linked.bindingId,recipientId:id(17),role:"parent",parentLinkId:id(18),recipientName:"Parent fictif",specimenOnly:true};
const grant={grantId:id(19),bindingId:linked.bindingId,recipientId:recipient.recipientId,recipientName:recipient.recipientName,role:recipient.role,parentLinkId:recipient.parentLinkId,validUntil:date,revokedAt:null,specimenOnly:true};
const open={kind:"open_scope",school,config,context,student,approver:staff},bind={kind:"bind_open",school,scope,circuit,authorizer:staff,publisher:staff};
const plan=(kind,c=linked,extra={})=>({kind,school,scope,circuit:c,...extra});
const cmd=p=>adminCommand(p," Motif confirmé ",7,id(99));
test("exact admin shortlists, school and tuple, ordered cursor, family link",()=>{
 assert.deepEqual(parseAdminSchools([school,{...school,id:id(20),status:"suspended"}]).length,2);
 assert.throws(()=>parseAdminSchools([{...school,status:"deleted"}]));
 assert.deepEqual(parseAdminPage("context_options",[context],{schoolId:school.id,configurationVersion:1},null),[context]);
 assert.deepEqual(parseAdminPage("student_options",[student],{schoolId:school.id,curriculumId:context.curriculumId,principalId:context.principalId},null),[student]);
 assert.deepEqual(parseAdminPage("scope_list",[scope],{schoolId:school.id},null),[scope]);
 assert.deepEqual(parseAdminPage("staff_options",[staff],{schoolId:school.id},null),[staff]);
 for(const v of [{...context,subjectCount:3},{...context,schoolId:id(99)},{...context,configurationVersion:2},{...context,email:"private"}])assert.throws(()=>parseAdminPage("context_options",[v],{schoolId:school.id,configurationVersion:1},null));
 assert.throws(()=>parseAdminPage("staff_options",[staff,staff],{schoolId:school.id},null));
 assert.throws(()=>parseAdminPage("staff_options",[staff],{schoolId:school.id},staff.userId));
 const ctx={schoolId:school.id,bindingId:linked.bindingId,studentId:student.studentId};
 assert.deepEqual(parseAdminPage("recipient_options",[recipient],ctx,null),[recipient]);
 assert.deepEqual(parseAdminPage("family_list",[grant],ctx,null),[grant]);
 for(const v of [{...recipient,parentLinkId:null},{...recipient,role:"student"},{...recipient,bindingId:id(99)}])assert.throws(()=>parseAdminPage("recipient_options",[v],ctx,null));
});
test("exact circuit and lifecycle actions, no implicit withdrawal or closure",()=>{
 assert.deepEqual(parseAdminCircuit(linked,scope),linked);
 assert.deepEqual(adminCircuitActions(circuit,true),{bind:true,grant:false,abandon:false,withdraw:false,close:true});
 assert.deepEqual(adminCircuitActions(linked,true),{bind:false,grant:true,abandon:true,withdraw:false,close:false});
 assert.deepEqual(adminCircuitActions(published,false),{bind:false,grant:false,abandon:false,withdraw:true,close:false});
 assert.equal(adminCircuitActions({...published,latestFinalAction:"withdrawn"},true).close,true);
 for(const v of [{...linked,caseVersion:4},{...linked,scopeId:id(99)},{...linked,publisherId:id(99)},{...circuit,latestFinalId:id(15)},{...linked,objectPath:"private"}])assert.throws(()=>parseAdminCircuit(v,scope));
 assert.equal(sameAdminRow(linked,{...linked}),true);assert.equal(sameAdminRow(linked,published),false);
});
test("explicit commands preserve exact identities and versions and enforce actor separation",()=>{
 assert.deepEqual(cmd(open),{endpoint:"open_scope",body:{p_school:school.id,p_reason:"Motif confirmé",p_period:context.periodId,p_class:context.classId,p_student:student.studentId,p_principal:context.principalId,p_approver:staff.userId,p_configuration_version:1,p_days:7}});
 assert.equal(cmd(bind).body.p_case_version,3);
 assert.equal(cmd(plan("family_grant",linked,{recipient})).body.p_link,recipient.parentLinkId);
 assert.equal(cmd(plan("family_revoke",linked,{grant})).body.p_grant,grant.grantId);
 assert.equal(cmd(plan("abandon")).body.p_expected,null);
 assert.equal(cmd(plan("emergency_withdraw",published)).body.p_expected,published.latestFinalId);
 assert.equal(cmd(plan("close_scope",circuit)).body.p_scope,scope.scopeId);
 for(const p of [{...open,student:{...student,principalId:id(99)}},{...open,school:{...school,status:"suspended"}},{...bind,publisher:{...staff,userId:id(21)}},plan("close_scope"),plan("family_grant",linked,{recipient:{...recipient,schoolId:id(99)}}),plan("family_revoke",linked,{grant:{...grant,revokedAt:date}})])assert.throws(()=>cmd(p));
 assert.throws(()=>adminCommand(open,"x",7,id(99)));assert.throws(()=>adminCommand(open,"Motif valide",8,id(99)));
 const advancedScope={...scope,mode:"advanced"},advancedCircuit={...circuit,mode:"advanced"},adv={...bind,scope:advancedScope,circuit:advancedCircuit,authorizer:{...staff,userId:id(21)},publisher:{...staff,userId:id(22)}};
 assert.equal(cmd(adv).body.p_publisher,id(22));assert.throws(()=>cmd({...adv,publisher:adv.authorizer}));
});
test("strict mutation response, uncertain is never success",()=>{
 const opened={schoolId:school.id,scopeId:scope.scopeId,policyId:scope.policyId,configurationVersion:1,validUntil:date,specimenOnly:true};
 assert.doesNotThrow(()=>parseAdminMutation(opened,open));
 assert.doesNotThrow(()=>parseAdminMutation({grantId:grant.grantId,bindingId:linked.bindingId,recipientId:recipient.recipientId,role:recipient.role,validUntil:date,specimenOnly:true},plan("family_grant",linked,{recipient})));
 assert.doesNotThrow(()=>parseAdminMutation({revoked:true,replayed:false,grantId:grant.grantId},plan("family_revoke",linked,{grant})));
 assert.throws(()=>parseAdminMutation({...opened,schoolId:id(99)},open));
 assert.throws(()=>parseAdminMutation({closed:true,replayed:false,scopeId:id(99)},plan("close_scope",circuit)));
});
test("dormant admin route, confirmed one mutation, re-read before action, no privileged key",()=>{
 const read=p=>readFileSync(p,"utf8"),api=read("src/features/official-documents/lib/r25PublicationUiApi.ts"),gate=read("src/features/official-documents/pages/R25PublicationGate.tsx"),page=read("src/features/official-documents/pages/R25AdminPublication.tsx"),routes=read("src/routes/router.tsx"),nav=read("src/layouts/DashboardLayout.tsx");
 assert.match(gate,/administration&&role!=="admin"/);assert.match(routes,/path: "admin\/r25-publication-access", element: <R25PublicationGate role="admin" administration/);assert.match(nav,/canOpenR25Ui\(user,"admin"\)&&<NavLink className=\{navItem\} to="\/app\/admin\/r25-publication-access"/);
 const execute=api.slice(api.indexOf("export async function executeR25Admin"),api.indexOf("export function r25AdminError"));
 assert.match(execute,/sameAdminRow\(fresh,plan.circuit\)/);assert.match(execute,/sameConfig\(fresh,plan.config\)/);assert.equal((execute.match(/await adminRpc\(/g)??[]).length,1);assert.match(execute,/ADMIN_UNCONFIRMED/);
 assert.doesNotMatch(execute,/SERVICE_ROLE|p_actor|p_session|localStorage|sessionStorage/);
 assert.match(page,/running.current=true/);assert.match(page,/crypto.randomUUID\(\)/);assert.match(page,/setEpoch\(v=>v\+1\)/);
});

test("admin supervises actual submitted, returned, refused and approved revision states",()=>{
 for(const revision of [1,2,50]){
  for(const state of ["submitted","correction_requested","refused","approved"]){
   const version=3*revision-(state==="submitted"?1:0),s={...scope,caseVersion:version,caseState:state},c={...circuit,caseVersion:version,caseState:state};
   assert.deepEqual(parseAdminPage("scope_list",[s],{schoolId:school.id},null),[s]);
   assert.deepEqual(parseAdminCircuit(c,s),c);
   assert.equal(adminDocumentRevision(c),revision);assert.equal(adminRevisionLabel(c),"R"+revision+" / V"+version);
   assert.equal(adminCircuitActions(c,true).bind,state==="approved");
   if(state==="approved"){
    const p={...bind,scope:s,circuit:c};
    assert.equal(cmd(p).body.p_case_version,version);
    assert.doesNotThrow(()=>parseAdminMutation({schoolId:school.id,scopeId:s.scopeId,caseId:s.caseId,bindingId:id(14),caseVersion:version,configurationVersion:1,windowUntil:date,specimenOnly:true},p));
    if(revision>1)assert.throws(()=>parseAdminCircuit(c,scope));
   }else{assert.throws(()=>cmd({...bind,scope:s,circuit:c}));}
  }
 }
 for(const [caseState,caseVersion] of [["approved",5],["submitted",6],["refused",0],["correction_requested",151],["draft",4],["approved",153]]){
  const s={...scope,caseState,caseVersion};assert.throws(()=>parseAdminPage("scope_list",[s],{schoolId:school.id},null));
 }
 assert.equal(adminDocumentRevision({caseId:null,caseVersion:null,caseState:null}),null);
});
