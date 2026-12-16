// Actual React pages and models, synthetic transport only.
import {familyViewer,familyList,familyDownload} from "./family-state.mjs";
const origin="http://127.0.0.1:5180";
const deny=()=>{throw Error("UNAVAILABLE");};
export function canOpenR25Ui(v,role){return import.meta.env.DEV&&location.origin===origin&&familyViewer(v,role);}
export async function readR25Documents(v,role,s){if(!canOpenR25Ui(v,role))deny();return familyList(v,role,s);}
export async function downloadR25Document(v,role,d,s){if(!canOpenR25Ui(v,role))deny();return familyDownload(v,role,d,s);}
export function r25UiError(e){
 if(e?.message==="R25_FAMILY_UNAVAILABLE")return "Ce bulletin n’est plus disponible pour votre compte.";
 if(e?.message==="CONTROLS_CHANGED")return "La configuration ou les droits ont changé. Actualisez les informations avant de continuer.";
 if(e?.message==="SESSION_CHANGED")return "La session a changé. Reconnectez-vous ou actualisez la page.";
 if(e?.message==="UNAVAILABLE")return "Ce service R2.5 n’est pas encore disponible.";
 return "Opération non confirmée. Actualisez les informations et vérifiez vos habilitations.";
}
export async function readR25Schools(){deny();}
export async function readR25Config(){deny();}
export async function saveR25Config(){deny();}
export async function readR25OperatorPage(){deny();}
export async function readR25OperatorControls(){deny();}
export async function executeR25OperatorAction(){deny();}
export async function readR25PdfPreparation(){deny();}
export async function executeR25PdfPreparation(){deny();}
export async function previewR25PreparedPdf(){deny();}
export async function readR25AdminSchools(){deny();}
export async function readR25AdminScopes(){deny();}
export async function readR25AdminOpening(){deny();}
export async function readR25AdminStudents(){deny();}
export async function readR25AdminStaff(){deny();}
export async function readR25AdminCircuit(){deny();}
export async function readR25AdminRecipients(){deny();}
export async function readR25AdminGrants(){deny();}
export async function executeR25Admin(){deny();}
export async function readR25PedSchools(){deny();}
export async function readR25PedPage(){deny();}
export async function readR25PedDetail(){deny();}
export async function readR25PedRevision(){deny();}
export async function readR25PedAppreciation(){deny();}
export async function executeR25PedAction(){deny();}
export const r25OperatorError=r25UiError,r25PdfPreparationError=r25UiError,r25AdminError=r25UiError;
