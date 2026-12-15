// Actual UI models, synthetic teacher-only transport. All other routes deny.
import {accounts} from "./fixtureAuth.jsx";
import {school,otherSchool,teacherPage,teacherDetail,teacherRevision,teacherAppreciation,teacherAction} from "./teacher-state.mjs";
import {allowedR25Viewer,parseSchools} from "@/features/official-documents/lib/r25PublicationUiModel";
const origin="http://127.0.0.1:5179";
const deny=(message="UNAVAILABLE")=>{throw Error(message);};
export function canOpenR25Ui(v,role){return import.meta.env.DEV&&location.origin===origin&&role==="teacher"&&allowedR25Viewer(v,role)&&[accounts.teacher.id,accounts.other.id].includes(v.id);}
function requireTeacher(v,s,named=false){if(s.aborted)deny("SESSION_CHANGED");if(!canOpenR25Ui(v,"teacher")||(named&&v.id!==accounts.teacher.id))deny();}
export async function readR25PedSchools(v,s){requireTeacher(v,s);return parseSchools([school,otherSchool]);}
export async function readR25PedPage(v,schoolId,after,s){requireTeacher(v,s);return v.id===accounts.teacher.id?teacherPage(schoolId,after):[];}
export async function readR25PedDetail(v,e,s){requireTeacher(v,s,true);return teacherDetail(e);}
export async function readR25PedRevision(v,e,d,selected,s){requireTeacher(v,s,true);return teacherRevision(e,d,selected);}
export async function readR25PedAppreciation(v,e,d,k,before,s){requireTeacher(v,s,true);return teacherAppreciation(e,d,k,before);}
export async function executeR25PedAction(v,e,d,a,key,s){requireTeacher(v,s,true);return teacherAction(e,d,a,key);}
export function r25UiError(e){
 if(e?.message==="CONTROLS_CHANGED")return "La configuration ou les droits ont changé. Actualisez les informations avant de continuer.";
 if(e?.message==="SESSION_CHANGED")return "La session a changé. Reconnectez-vous ou actualisez la page.";
 return "Ce service R2.5 n’est pas encore disponible.";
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
export async function readR25Documents(){deny();}
export async function downloadR25Document(){deny();}
export const r25OperatorError=r25UiError,r25PdfPreparationError=r25UiError,r25AdminError=r25UiError;
