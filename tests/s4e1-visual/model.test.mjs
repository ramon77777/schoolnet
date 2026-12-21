import assert from "node:assert/strict";
import test from "node:test";
import {readFileSync} from "node:fs";
import {parseRoom,parseSlot,parsePage,confirmRoom,confirmSlot,timetableError} from "../../src/features/timetable/lib/schoolTimetableModel.ts";
import {SCHOOL_TIMETABLE_RELEASED} from "../../src/features/timetable/lib/schoolTimetableRelease.ts";
const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const schoolId=id(1),yearId=id(2);
const room={id:id(3),schoolId,code:"SAL-000001",name:"Salle 01",capacity:45,notes:null,isActive:true,version:1,updatedAt:"2026-12-08T10:00:00Z"};
const slot={id:id(4),schoolId,yearId,classId:id(5),className:"6e A",courseId:id(6),courseTitle:"Mathématiques",teacherId:id(7),teacherName:"Enseignant A",assignmentId:id(8),linkId:id(9),roomId:room.id,roomName:room.name,day:1,startsAt:"08:00:00",endsAt:"10:00:00",notes:null,isActive:true,version:1,updatedAt:room.updatedAt,sourceAvailable:true};
test("coordinated open release and no fixture in real adapter",()=>{
 assert.equal(SCHOOL_TIMETABLE_RELEASED,true);
 const api=readFileSync("src/features/timetable/lib/schoolTimetableApi.ts","utf8");
 assert.match(api,/!SCHOOL_TIMETABLE_RELEASED\|\|areSchoolAssignmentsReadOnly\(\)/);
 assert.doesNotMatch(api,/fixture|\.from\(/);
});
test("room scope and version",()=>{
 assert.deepEqual(parseRoom(room,schoolId),room);
 assert.throws(()=>parseRoom(room,id(99)),/INVALID_SCOPE/);
 for(const version of [0,1.5,Number.MAX_SAFE_INTEGER+1])assert.throws(()=>parseRoom({...room,version},schoolId));
});
test("bounded pages and cursor contract",()=>{
 assert.deepEqual(parsePage({items:[room],nextCursor:null},v=>parseRoom(v,schoolId)).items,[room]);
 assert.throws(()=>parsePage({items:Array(101).fill(room),nextCursor:null},v=>v));
 assert.throws(()=>parsePage({items:[room],nextCursor:"not-uuid"},v=>v));
});
test("slot scope and invalid times or source",()=>{
 assert.deepEqual(parseSlot(slot,schoolId,yearId),slot);
 assert.throws(()=>parseSlot(slot,schoolId,id(99)),/INVALID_SCOPE/);
 assert.throws(()=>parseSlot({...slot,day:8},schoolId,yearId));
 assert.throws(()=>parseSlot({...slot,endsAt:"07:00"},schoolId,yearId));
 assert.throws(()=>parseSlot({...slot,sourceAvailable:null},schoolId,yearId));
});
test("confirm room result",()=>{
 const draft={name:"Salle 01",capacity:45,notes:null};
 confirmRoom(room,schoolId,{action:"create",draft});
 assert.throws(()=>confirmRoom({...room,capacity:50},schoolId,{action:"create",draft}),/UNCONFIRMED/);
 confirmRoom({...room,isActive:false,version:2},schoolId,{action:"set_active",room,active:false});
 assert.throws(()=>confirmRoom({...room,isActive:true,version:2},schoolId,{action:"set_active",room,active:false}),/UNCONFIRMED/);
});
test("confirm slot result without display metadata",()=>{
 const {className,courseTitle,teacherName,roomName,sourceAvailable,...base}=slot;
 const draft={linkId:slot.linkId,day:1,startsAt:"08:00",endsAt:"10:00",roomId:slot.roomId,notes:null};
 confirmSlot(base,schoolId,yearId,{action:"create",draft});
 assert.throws(()=>confirmSlot({...base,linkId:id(99)},schoolId,yearId,{action:"create",draft}),/UNCONFIRMED/);
});
test("errors do not disclose backend detail",()=>{
 assert.equal(timetableError({code:"23P01",message:"E1_SLOT_TEACHER_BUSY",details:"secret"}),"Cet enseignant est indisponible sur cette plage horaire.");
 assert.doesNotMatch(timetableError({code:"XX000",message:"secret data"}),/secret/);
 assert.match(timetableError({code:"PGRST202"}),/activation/);
});
