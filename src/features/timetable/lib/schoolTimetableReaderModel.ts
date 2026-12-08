import type {TimetableDayOfWeek} from "../types/timetable.types";
export type ReaderRole="teacher"|"student"|"parent";
export type Child={id:string;name:string;schoolName:string;className:string;yearName:string};
export type ReaderSlot={id:string;schoolId:string;schoolName:string;yearId:string;schoolYearName:string;classId:string;className:string;courseId:string;courseTitle:string;teacherName:string;roomName:string|null;roomCode:string|null;dayOfWeek:TimetableDayOfWeek;startsAt:string;endsAt:string;notes:null};
export type ReaderTransport={context(signal:AbortSignal):Promise<{children:Child[]}>;slots(childId:string|null,signal:AbortSignal):Promise<ReaderSlot[]>};
function record(v:unknown){if(!v||typeof v!=="object"||Array.isArray(v))throw Error("INVALID_READER_RESPONSE");return v as Record<string,unknown>}
function text(v:unknown){if(typeof v!=="string")throw Error("INVALID_READER_RESPONSE");return v}
function id(v:unknown){const s=text(v);if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s))throw Error("INVALID_READER_RESPONSE");return s}
function nullable(v:unknown){return v===null?null:text(v)}
function clock(v:unknown){const s=text(v);if(!/^(?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:\.\d+)?)?$/.test(s))throw Error("INVALID_READER_RESPONSE");return s}
export function parseReaderContext(v:unknown,role:ReaderRole){
 const x=record(v);if(x.role!==role||!Array.isArray(x.children)||x.children.length>100||(role!=="parent"&&x.children.length))throw Error("INVALID_READER_SCOPE");
 const children:Child[]=x.children.map(v=>{const c=record(v);return {id:id(c.id),name:text(c.name),schoolName:text(c.schoolName),className:text(c.className),yearName:text(c.yearName)}});
 if(new Set(children.map(c=>c.id)).size!==children.length)throw Error("INVALID_READER_RESPONSE");
 return {children};
}
export function parseReaderPage(v:unknown,role:ReaderRole,childId:string|null){
 const x=record(v);if(x.role!==role||x.studentId!==childId||!Array.isArray(x.items)||x.items.length>100||(role==="parent")!==(childId!==null))throw Error("INVALID_READER_SCOPE");
 const items:ReaderSlot[]=x.items.map(v=>{
  const s=record(v);const startsAt=clock(s.startsAt),endsAt=clock(s.endsAt);
  if(typeof s.day!=="number"||!Number.isInteger(s.day)||s.day<1||s.day>7||startsAt>=endsAt||["notes","createdBy","assignmentId","linkId","studentId"].some(k=>Object.prototype.hasOwnProperty.call(s,k)))throw Error("INVALID_READER_RESPONSE");
  return {id:id(s.id),schoolId:id(s.schoolId),schoolName:text(s.schoolName),yearId:id(s.yearId),schoolYearName:text(s.yearName),classId:id(s.classId),className:text(s.className),courseId:id(s.courseId),courseTitle:text(s.courseTitle),teacherName:text(s.teacherName),roomName:nullable(s.roomName),roomCode:nullable(s.roomCode),dayOfWeek:s.day as TimetableDayOfWeek,startsAt,endsAt,notes:null};
 });
 return {items,nextCursor:x.nextCursor===null?null:id(x.nextCursor)};
}
