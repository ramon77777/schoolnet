// S4-E.1.5. Typed contract for the candidate school RPCs; no demo or database dependency.
import type { TimetableDayOfWeek } from "../types/timetable.types";
export type School = { id:string; name:string; code:string };
export type Year = { id:string; name:string; isCurrent:boolean };
export type Room = { id:string; schoolId:string; code:string; name:string; capacity:number|null; notes:string|null; isActive:boolean; version:number; updatedAt:string };
export type CourseOption = { linkId:string; classId:string; className:string; courseId:string; courseTitle:string; teacherId:string; teacherName:string; assignmentId:string; subjectId:string; subjectName:string };
export type Slot = { id:string; schoolId:string; yearId:string; classId:string; className:string; courseId:string; courseTitle:string; teacherId:string; teacherName:string; assignmentId:string; linkId:string; roomId:string|null; roomName:string|null; day:TimetableDayOfWeek; startsAt:string; endsAt:string; notes:string|null; isActive:boolean; version:number; updatedAt:string; sourceAvailable:boolean };
export type RoomDraft = { name:string; capacity:number|null; notes:string|null };
export type SlotDraft = { linkId:string; day:TimetableDayOfWeek; startsAt:string; endsAt:string; roomId:string|null; notes:string|null };
export type RoomCommand = { action:"create"; draft:RoomDraft } | { action:"update"; room:Room; draft:RoomDraft } | { action:"set_active"; room:Room; active:boolean };
export type SlotCommand = { action:"create"; draft:SlotDraft } | { action:"update"; slot:Slot; draft:SlotDraft } | { action:"set_active"; slot:Slot; active:boolean };
export type Plan = { rooms:Room[]; options:CourseOption[]; slots:Slot[] };
export type SchoolTimetableTransport = {
 schools(signal:AbortSignal):Promise<School[]>;
 years(schoolId:string,signal:AbortSignal):Promise<Year[]>;
 rooms(schoolId:string,signal:AbortSignal):Promise<Room[]>;
 plan(schoolId:string,yearId:string,signal:AbortSignal):Promise<Plan>;
 writeRoom(schoolId:string,command:RoomCommand,signal:AbortSignal):Promise<void>;
 writeSlot(schoolId:string,yearId:string,command:SlotCommand,signal:AbortSignal):Promise<void>;
};
type Row=Record<string,unknown>;
export function row(v:unknown):Row {
 if(!v||typeof v!=="object"||Array.isArray(v))throw Error("INVALID_CONTRACT");
 return v as Row;
}
function text(v:unknown):string {if(typeof v!=="string")throw Error("INVALID_CONTRACT");return v}
function id(v:unknown):string {const s=text(v);if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s))throw Error("INVALID_CONTRACT");return s}
function nullable(v:unknown):string|null {return v===null?null:text(v)}
function bool(v:unknown):boolean {if(typeof v!=="boolean")throw Error("INVALID_CONTRACT");return v}
function positive(v:unknown):number {if(typeof v!=="number"||!Number.isSafeInteger(v)||v<1)throw Error("INVALID_CONTRACT");return v}
function time(v:unknown):string {const s=text(v);if(!/^(?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:\.\d+)?)?$/.test(s))throw Error("INVALID_CONTRACT");return s}
export function parseRoom(v:unknown,schoolId:string):Room {
 const x=row(v);if(id(x.schoolId)!==schoolId)throw Error("INVALID_SCOPE");
 return {id:id(x.id),schoolId,code:text(x.code),name:text(x.name),capacity:x.capacity===null?null:positive(x.capacity),notes:nullable(x.notes),isActive:bool(x.isActive),version:positive(x.version),updatedAt:text(x.updatedAt)};
}
export function parseOption(v:unknown):CourseOption {
 const x=row(v);return {linkId:id(x.linkId),classId:id(x.classId),className:text(x.className),courseId:id(x.courseId),courseTitle:text(x.courseTitle),teacherId:id(x.teacherId),teacherName:text(x.teacherName),assignmentId:id(x.assignmentId),subjectId:id(x.subjectId),subjectName:text(x.subjectName)};
}
function slotBase(v:unknown,schoolId:string,yearId:string) {
 const x=row(v);if(id(x.schoolId)!==schoolId||id(x.yearId)!==yearId)throw Error("INVALID_SCOPE");
 const day=positive(x.day);if(day>7)throw Error("INVALID_CONTRACT");
 const startsAt=time(x.startsAt),endsAt=time(x.endsAt);if(startsAt>=endsAt)throw Error("INVALID_CONTRACT");
 return {id:id(x.id),schoolId,yearId,classId:id(x.classId),courseId:id(x.courseId),teacherId:id(x.teacherId),assignmentId:id(x.assignmentId),linkId:id(x.linkId),roomId:x.roomId===null?null:id(x.roomId),day:day as TimetableDayOfWeek,startsAt,endsAt,notes:nullable(x.notes),isActive:bool(x.isActive),version:positive(x.version),updatedAt:text(x.updatedAt)};
}
export function parseSlot(v:unknown,schoolId:string,yearId:string):Slot {
 const x=row(v);
 return {...slotBase(x,schoolId,yearId),className:text(x.className),courseTitle:text(x.courseTitle),teacherName:text(x.teacherName),roomName:nullable(x.roomName),sourceAvailable:bool(x.sourceAvailable)};
}
export function confirmRoom(v:unknown,schoolId:string,c:RoomCommand) {
 const next=parseRoom(v,schoolId);
 if(c.action==="create"){if(next.version!==1||!next.isActive||next.name!==c.draft.name||next.capacity!==c.draft.capacity||next.notes!==c.draft.notes)throw Error("UNCONFIRMED");return}
 if(next.id!==c.room.id||next.code!==c.room.code||![c.room.version,c.room.version+1].includes(next.version))throw Error("UNCONFIRMED");
 if(c.action==="update"&&(next.name!==c.draft.name||next.capacity!==c.draft.capacity||next.notes!==c.draft.notes||next.isActive!==c.room.isActive))throw Error("UNCONFIRMED");
 if(c.action==="set_active"&&next.isActive!==c.active)throw Error("UNCONFIRMED");
}
export function confirmSlot(v:unknown,schoolId:string,yearId:string,c:SlotCommand) {
 const next=slotBase(v,schoolId,yearId);
 if(c.action==="create"&&(next.version!==1||!next.isActive))throw Error("UNCONFIRMED");
 if(c.action!=="create"&&(next.id!==c.slot.id||![c.slot.version,c.slot.version+1].includes(next.version)))throw Error("UNCONFIRMED");
 if(c.action==="set_active"){if(next.isActive!==c.active)throw Error("UNCONFIRMED");return}
 const d=c.draft;
 const norm=(s:string)=>s.length===5?s+":00":s;
 if(next.linkId!==d.linkId||next.roomId!==d.roomId||next.day!==d.day||norm(next.startsAt)!==norm(d.startsAt)||norm(next.endsAt)!==norm(d.endsAt)||next.notes!==d.notes)throw Error("UNCONFIRMED");
}
export function parsePage<T>(v:unknown,parse:(v:unknown)=>T) {
 const x=row(v);if(!Array.isArray(x.items)||x.items.length>100)throw Error("INVALID_CONTRACT");
 return {items:x.items.map(parse),nextCursor:x.nextCursor===null?null:id(x.nextCursor)};
}
export function timetableError(cause:unknown):string {
 const e=cause&&typeof cause==="object"?cause as {code?:string;message?:string}:{};
 const messages:Record<string,string>={
 E1_SLOT_CLASS_BUSY:"Cette classe possède déjà un cours sur cette plage horaire.",
 E1_SLOT_TEACHER_BUSY:"Cet enseignant est indisponible sur cette plage horaire.",
 E1_SLOT_ROOM_BUSY:"Cette salle est déjà occupée sur cette plage horaire.",
 E1_ROOM_NAME_EXISTS:"Une salle porte déjà ce nom dans cet établissement.",
 E1_ROOM_IN_USE:"Cette salle est utilisée par un créneau actif. Libérez le créneau avant de la désactiver.",
 E1_SLOT_SOURCE_UNAVAILABLE:"Le cours ou son affectation n'est plus disponible.",
 E1_SLOT_REGULARIZATION_REQUIRED:"Ce créneau doit être régularisé : désactivez-le, puis réactivez-le après vérification de ses affectations.",
 E1_SLOT_ROOM_UNAVAILABLE:"La salle sélectionnée n'est plus disponible.",
 };
 if(e.message&&Object.hasOwnProperty.call(messages,e.message))return messages[e.message];
 if(e.code==="PGRST202")return "Module en attente d'activation sur ce serveur.";
 if(e.code==="40001"||e.code==="40P01")return "Les données ont changé. Actualisez puis recommencez votre modification.";
 if(e.code==="42501")return "Accès ou opération non autorisé.";
 if(e.code==="23P01")return "Ce créneau entre en conflit avec une réservation.";
 if(e.code==="22023"||e.code==="23514")return "Les informations saisies ne sont pas valides.";
 return "Opération non confirmée. Vérifiez les données actualisées avant de recommencer.";
}
