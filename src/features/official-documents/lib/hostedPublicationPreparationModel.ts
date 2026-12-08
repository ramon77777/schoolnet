import {isUuid,validDraftScope,type DraftScope} from "./pedagogicalBulletinDraftModel.ts";
import {type ProductionProof} from "./hostedBatchProductionModel.ts";
export type PreparationStatus="verified"|"missing"|"unverified";
export type PreparationCheck={id:"approval"|"information"|"pdf"|"visa";label:string;status:PreparationStatus;detail:string};
export type PublicationPreparation={revision:number|null;checks:PreparationCheck[];documentChecked:boolean;publicationEnabled:false;blockers:readonly string[]};
const blocked=[
 "Autorisation de publication distincte de l’approbation à mettre en place.",
 "Responsable habilité à publier et à retirer les bulletins à désigner.",
 "Accès de l’élève et des parents liés à vérifier côté serveur.",
 "Téléchargement privé, vérification des fichiers et retrait à valider avant activation."
] as const;
const hash=(v:unknown):v is string=>typeof v==="string"&&/^[a-f0-9]{64}$/.test(v);
export function publicationPreparation(scope:DraftScope,studentId:string,proof:ProductionProof|null):PublicationPreparation{
 const checks:PreparationCheck[]=[
  {id:"approval",label:"Bulletin approuvé",status:"unverified",detail:"Dossier à vérifier."},
  {id:"information",label:"Informations du bulletin vérifiées",status:"unverified",detail:"Vérification non confirmée."},
  {id:"pdf",label:"PDF enregistré et présent",status:"unverified",detail:"Fichier à vérifier."},
  {id:"visa",label:"Visa administratif enregistré",status:"unverified",detail:"Visa à vérifier."}
 ];
 const result:PublicationPreparation={revision:null,checks,documentChecked:false,publicationEnabled:false,blockers:blocked};
 if(!proof||!validDraftScope(scope)||!isUuid(studentId)||proof.caseRead.canDecide!==true||proof.caseRead.studentId!==studentId||proof.professional.studentId!==studentId||!(["schoolId","schoolYearId","classId","periodId"] as const).every(k=>proof.caseRead[k]===scope[k]&&proof.professional[k]===scope[k]))return result;
 const c=proof.caseRead.case,p=proof.professional;
 if(!c||!isUuid(c.caseId)||p.caseId!==c.caseId||p.version!==c.version||p.documentRevision!==c.documentRevision||p.caseState!==c.state)return result;
 result.revision=c.documentRevision;
 const approved=c.state==="approved"&&c.documentRevision>=2;
 checks[0]={...checks[0],status:approved?"verified":"missing",detail:approved?"Révision approuvée, non publiée.":"Le bulletin professionnel doit être approuvé."};
 const coherent=approved&&p.state==="ready"&&p.frozenProfessional===true&&p.frozenDetails?.pilotOnly===true&&hash(p.digest)&&p.digest===p.frozenDigest;
 checks[1]={...checks[1],status:coherent?"verified":approved?"missing":"unverified",detail:coherent?"Les informations actuelles correspondent au bulletin approuvé.":"Les informations ou la révision doivent être contrôlées."};
 const pdf=proof.pdf;
 const samePdf=coherent&&!!pdf&&pdf.caseId===c.caseId&&pdf.version===c.version&&pdf.documentRevision===c.documentRevision&&pdf.state===c.state&&pdf.sourceReady===true;
 const filePresent=!!samePdf&&!!pdf&&!!pdf.pdf&&pdf.pdf.objectValid===true&&hash(pdf.pdf.sha256)&&Number.isSafeInteger(pdf.pdf.bytes)&&pdf.pdf.bytes>=500&&pdf.pdf.bytes<=1048576;
 checks[2]={...checks[2],status:filePresent?"verified":samePdf?"missing":"unverified",detail:filePresent?"Présence et identité du fichier confirmées par le registre. Les octets n’ont pas été relus dans cet écran.":"Générer ou vérifier le PDF de cette révision."};
 const visa=!!filePresent&&!!pdf&&pdf.canPreview===true&&pdf.canVisa===false&&typeof pdf.visaAt==="string"&&Number.isFinite(Date.parse(pdf.visaAt));
 checks[3]={...checks[3],status:visa?"verified":filePresent?"missing":"unverified",detail:visa?"Visa associé au PDF de cette révision.":"Enregistrer le visa administratif après avoir vérifié le PDF."};
 result.documentChecked=checks.every(c=>c.status==="verified");
 return result;
}
