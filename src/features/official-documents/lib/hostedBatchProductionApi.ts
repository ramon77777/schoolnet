import {type DraftScope} from "./pedagogicalBulletinDraftModel";
import {isHostedPilot,readPilotCase,actPilot} from "./pedagogicalBulletinPilotApi";
import {readHostedProfessional,submitHostedProfessional} from "./hostedProfessionalApi";
import {readHostedPdfControls,performHostedPdf} from "./hostedBulletinPdfApi";
import {readCoordinationPreview} from "./pedagogicalBulletinDraftApi";
import {readHostedIdentityAttendance} from "./hostedIdentityAttendanceApi";
import {readHostedRanking} from "./hostedBulletinRankingApi";
import {readHostedCouncil} from "./hostedCouncilApi";
import {readHostedSubjectVisas} from "./hostedSubjectVisaApi";
import {stableProofKey,productionEligible,type ProductionProof,type ProductionRow,type ProductionAction,type LiveReview} from "./hostedBatchProductionModel";
export async function readProductionProof(scope:DraftScope,studentId:string,action:ProductionAction):Promise<ProductionProof|null>{
 if(!isHostedPilot(scope,studentId))throw Error("Périmètre pilote indisponible");
 const caseRead=await readPilotCase(scope,studentId),row=caseRead.case;
 if(!row)return null; // First constitution stays with the existing individual pilot route.
 const professional=await readHostedProfessional(scope,studentId,row);
 let pdf:ProductionProof["pdf"]=null,live:LiveReview|null=null;
 if(action==="submit"&&caseRead.canSubmit&&professional.canSubmit){
  const pedagogy=await readCoordinationPreview(scope,studentId);
  const [identityAttendance,ranking,council,visas]=await Promise.all([
   readHostedIdentityAttendance(scope,studentId),readHostedRanking(scope,studentId,pedagogy.subjects.map(s=>s.subjectId)),readHostedCouncil(scope,studentId),readHostedSubjectVisas(scope,studentId,null)]);
  live={pedagogy,identityAttendance,ranking,council,visas};
  // A cross-RPC read is not a SQL snapshot: bracket it with a fresh case/readiness
  // check and refuse mismatches. The existing write still verifies the digest.
  const again=await readPilotCase(scope,studentId);
  if(!again.case||stableProofKey(again)!==stableProofKey(caseRead)||stableProofKey(await readHostedProfessional(scope,studentId,again.case))!==stableProofKey(professional))throw Error("Sources modifiées");
 }
 if((action==="prepare"||action==="visa")&&caseRead.canDecide&&row.state==="approved"&&row.documentRevision>=2)pdf=await readHostedPdfControls(scope,studentId,row);
 return {caseRead,professional,pdf,live};
}
export async function actProduction(scope:DraftScope,student:ProductionRow,p:ProductionProof,action:ProductionAction){
 if(!isHostedPilot(scope,student.studentId)||!productionEligible({...student,proof:p},action)||!p.caseRead.case)throw Error("Action non autorisée");
 const row=p.caseRead.case;
 if(action==="submit"){await submitHostedProfessional(scope,student.studentId,row,p.professional,p.professional.attendanceState==="no_sessions"&&student.ackUnknown,crypto.randomUUID());return;}
 if(action==="approve"){await actPilot(scope,student.studentId,row,"approval_granted",null,crypto.randomUUID());return;}
 if(!p.pdf)throw Error("Contrôles PDF absents");
 await performHostedPdf(scope,student.studentId,row,p.pdf,action);
}
export async function previewProductionPdf(scope:DraftScope,student:ProductionRow,p:ProductionProof){
 const row=p.caseRead.case;
 if(!isHostedPilot(scope,student.studentId)||!p.caseRead.canDecide||!row||row.documentRevision<2||!p.pdf?.canPreview||!p.pdf.pdf?.objectValid)throw Error("PDF non autorisé");
 return performHostedPdf(scope,student.studentId,row,p.pdf,"preview");
}
