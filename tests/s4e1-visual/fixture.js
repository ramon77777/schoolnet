// In-memory UI fixture, no real authorization, no network.
const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const schools=[{id:id(1),name:"Établissement A",code:"TEST-A"},{id:id(2),name:"Établissement B",code:"TEST-B"}];
const years=[{id:id(3),name:"2026-2027",isCurrent:true},{id:id(4),name:"2025-2026",isCurrent:false}];
let seq=0;
const stamp="2026-12-08T10:00:00Z";
const room=(schoolId,name,capacity)=>({id:crypto.randomUUID(),schoolId,code:"SAL-"+String(++seq).padStart(6,"0"),name,capacity,notes:null,isActive:true,version:1,updatedAt:stamp});
const rooms=[room(id(1),"Salle 01",45),room(id(2),"Salle 01",50)];
const options=[{linkId:id(10),classId:id(11),className:"6e A",courseId:id(12),courseTitle:"Mathématiques",teacherId:id(13),teacherName:"Enseignant A",assignmentId:id(14),subjectId:id(15),subjectName:"Mathématiques"},{linkId:id(20),classId:id(21),className:"6e A",courseId:id(22),courseTitle:"Français",teacherId:id(23),teacherName:"Enseignant B",assignmentId:id(24),subjectId:id(25),subjectName:"Français"}];
const slots=[];
const fail=(code,message)=>{throw {code,message}};
const copy=(value,signal)=>{if(signal.aborted)throw Error("aborted");return structuredClone(value)};
export const transport={
 schools:async s=>copy(schools,s),
 years:async(_school,s)=>copy(years,s),
 rooms:async(school,s)=>copy(rooms.filter(r=>r.schoolId===school),s),
 plan:async(school,year,s)=>copy({rooms:rooms.filter(r=>r.schoolId===school),options:year===id(3)?[options[school===id(1)?0:1]]:[],slots:slots.filter(t=>t.schoolId===school&&t.yearId===year)},s),
 async writeRoom(school,c,s){
  copy(null,s);
  const r=c.action==="create"?null:rooms.find(r=>r.id===c.room.id&&r.schoolId===school);
  if(c.action!=="create"&&(!r||r.version!==c.room.version))fail("40001","STALE");
  if(c.action==="set_active"){
   if(!c.active&&slots.some(t=>t.roomId===r.id&&t.isActive))fail("23514","E1_ROOM_IN_USE");
   r.isActive=c.active;r.version++;return;
  }
  if(rooms.some(r2=>r2.id!==r?.id&&r2.schoolId===school&&r2.name.toLowerCase()===c.draft.name.toLowerCase()))fail("23505","E1_ROOM_NAME_EXISTS");
  if(r){Object.assign(r,c.draft,{version:r.version+1});return}
  rooms.push({...room(school,c.draft.name,c.draft.capacity),notes:c.draft.notes});
 },
 async writeSlot(school,year,c,s){
  copy(null,s);const t=c.action==="create"?null:slots.find(t=>t.id===c.slot.id&&t.schoolId===school&&t.yearId===year);
  if(c.action!=="create"&&(!t||t.version!==c.slot.version))fail("40001","STALE");
  if(c.action==="set_active"&&!c.active){t.isActive=false;t.version++;return}
  const d=c.action==="set_active"?t:c.draft;
  const o=options[school===id(1)?0:1];
  if(year!==id(3)||d.linkId!==o.linkId)fail("42501","E1_SLOT_SOURCE_UNAVAILABLE");
  const r=d.roomId?rooms.find(r=>r.id===d.roomId&&r.schoolId===school&&r.isActive):null;
  if(d.roomId&&!r)fail("42501","E1_SLOT_ROOM_UNAVAILABLE");
  if(slots.some(x=>x.id!==t?.id&&x.yearId===year&&x.isActive&&x.day===d.day&&x.classId===o.classId&&x.startsAt<d.endsAt&&d.startsAt<x.endsAt))fail("23P01","E1_SLOT_CLASS_BUSY");
  const next={...o,...d,schoolId:school,yearId:year,roomName:r?.name??null,isActive:c.action==="update"?t.isActive:true,sourceAvailable:true,updatedAt:stamp};
  if(t){Object.assign(t,next,{version:t.version+1});return}
  slots.push({...next,id:crypto.randomUUID(),version:1});
 }
};

// Reader views reuse this synthetic schedule. No legacy/family data loaded from a server.
export function reader(role){
 const children=role==="parent"?[{id:id(101),name:"Enfant A",schoolName:schools[0].name,className:"6e A",yearName:years[0].name},{id:id(102),name:"Enfant B",schoolName:schools[1].name,className:"6e A",yearName:years[0].name}]:[];
 return {context:async s=>copy({children},s),slots:async(child,s)=>{
  if(role==="parent"&&!children.some(c=>c.id===child))fail("42501","UNAVAILABLE");
  const allowed=slots.filter(t=>t.isActive&&t.sourceAvailable&&(role==="teacher"?t.teacherId===id(13):t.schoolId===(child===id(102)?id(2):id(1))));
  return copy(allowed.map(t=>({id:t.id,schoolId:t.schoolId,schoolName:schools.find(s=>s.id===t.schoolId).name,yearId:t.yearId,schoolYearName:years[0].name,classId:t.classId,className:t.className,courseId:t.courseId,courseTitle:t.courseTitle,teacherName:t.teacherName,roomName:t.roomName,roomCode:rooms.find(r=>r.id===t.roomId)?.code??null,dayOfWeek:t.day,startsAt:t.startsAt,endsAt:t.endsAt,notes:null})),s);
 }};
}
