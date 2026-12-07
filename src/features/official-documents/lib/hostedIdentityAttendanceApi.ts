import {supabase} from "@/lib/supabaseClient";
import {isHostedPilot} from "./pedagogicalBulletinPilotApi";
import {isUuid,type DraftScope} from "./pedagogicalBulletinDraftModel";
import {isHostedIdentityAttendance,isIdentityForm,type HostedIdentityAttendance,type IdentityForm,type PhotoAction} from "./hostedIdentityAttendanceModel";
function args(scope:DraftScope,studentId:string){
 if(!isHostedPilot(scope,studentId))throw Error("Périmètre pilote indisponible.");
 return {p_school_id:scope.schoolId,p_period_id:scope.periodId,p_class_id:scope.classId,p_student_id:studentId};
}
export async function readHostedIdentityAttendance(scope:DraftScope,studentId:string):Promise<HostedIdentityAttendance>{
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_identity_attendance",args(scope,studentId));
 if(error)throw error;
 if(!isHostedIdentityAttendance(data,scope,studentId))throw Error("Projection non conforme.");
 return data;
}
export async function saveHostedIdentity(scope:DraftScope,studentId:string,current:HostedIdentityAttendance,identity:IdentityForm,action:PhotoAction,photo:string|null){
 if(!isHostedIdentityAttendance(current,scope,studentId)||!current.identity.canEdit||!isIdentityForm(identity,current.identity.recordVersion>0)
 ||!["keep","remove","replace"].includes(action)||(action==="replace"?typeof photo!=="string"||photo.length>174764||!/^[A-Za-z0-9+/]+={0,2}$/.test(photo):photo!==null))throw Error("Données non conformes.");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_identity_save_auto",{...args(scope,studentId),p_expected_event_id:current.identity.recordId,p_identity:identity,p_photo_action:action,p_photo_base64:photo});
 if(error)throw error;
 if(!data||!isUuid(data.eventId)||data.version!==current.identity.recordVersion+1)throw Error("Enregistrement non confirmé.");
}
export async function readHostedIdentityPhoto(scope:DraftScope,studentId:string,current:HostedIdentityAttendance):Promise<Blob>{
 if(!isHostedIdentityAttendance(current,scope,studentId)||current.identity.photoState!=="recorded"||!current.identity.recordId)throw Error("Photo indisponible.");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_identity_photo",{...args(scope,studentId),p_event_id:current.identity.recordId});
 if(error)throw error;
 if(!data||data.eventId!==current.identity.recordId||data.sha256!==current.identity.photoSha256||typeof data.base64!=="string"||data.base64.length>174764||!/^[A-Za-z0-9+/]+={0,2}$/.test(data.base64))throw Error("Photo non conforme.");
 const bytes=Uint8Array.from(atob(data.base64),c=>c.charCodeAt(0));
 if(bytes.length<64||bytes.length>131072||bytes[0]!==255||bytes[1]!==216||bytes[2]!==255||bytes[bytes.length-2]!==255||bytes[bytes.length-1]!==217)throw Error("Photo non conforme.");
 const digest=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes))).map(n=>n.toString(16).padStart(2,"0")).join("");
 if(digest!==data.sha256)throw Error("Empreinte de la photo incorrecte.");
 return new Blob([bytes],{type:"image/jpeg"});
}
export async function normalizeSchoolPhoto(file:File):Promise<string>{
 if(!["image/jpeg","image/png","image/webp"].includes(file.type)||file.size>3*1024*1024)throw Error("Photo JPG, PNG ou WebP de 3 Mo maximum.");
 const bitmap=await createImageBitmap(file);
 try{
  if(bitmap.width<1||bitmap.height<1||bitmap.width*bitmap.height>25000000)throw Error("Dimensions de la photo non autorisées.");
  const canvas=document.createElement("canvas");const scale=Math.min(1,480/Math.max(bitmap.width,bitmap.height));
  canvas.width=Math.max(1,Math.round(bitmap.width*scale));canvas.height=Math.max(1,Math.round(bitmap.height*scale));
  const ctx=canvas.getContext("2d");if(!ctx)throw Error("Photo non traitée.");
  ctx.fillStyle="#ffffff";ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(bitmap,0,0,canvas.width,canvas.height);
  for(const quality of [0.82,0.65,0.45,0.25]){
   const encoded=canvas.toDataURL("image/jpeg",quality);
   if(!encoded.startsWith("data:image/jpeg;base64,"))throw Error("Conversion JPEG indisponible.");
   const b64=encoded.slice("data:image/jpeg;base64,".length);
   if(b64.length<=174764&&atob(b64).length<=131072&&atob(b64).length>=64)return b64;
  }
  throw Error("La photo compressée dépasse 128 Kio.");
 }finally{bitmap.close();}
}
