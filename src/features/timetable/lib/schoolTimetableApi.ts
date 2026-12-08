import {supabase} from "@/lib/supabaseClient";
import {getAdminSchools,getActiveSchoolAdmins} from "@/features/schools/lib/schoolManagementApi";
import {filterSchoolsForLocalAdmin} from "@/features/schools/lib/schoolPedagogyOverview";
import {getLocalSchoolClassCatalog} from "@/features/schools/lib/schoolClassesApi";
import {areSchoolAssignmentsReadOnly} from "@/features/schools/lib/schoolAssignmentWritePolicy";
import {SCHOOL_TIMETABLE_RELEASED} from "./schoolTimetableRelease";
import {parseRoom,parseOption,parseSlot,parsePage,confirmRoom,confirmSlot,type SchoolTimetableTransport,type RoomCommand,type SlotCommand} from "./schoolTimetableModel";

export function createSchoolTimetableTransport(userId:string):SchoolTimetableTransport {
 async function verify(signal:AbortSignal) {
  if(signal.aborted||!SCHOOL_TIMETABLE_RELEASED||areSchoolAssignmentsReadOnly())throw Error("UNAVAILABLE");
  const {data,error}=await supabase.auth.getSession();
  if(error||!data.session||data.session.user.id!==userId||signal.aborted)throw Error("UNAVAILABLE");
  return data.session.access_token;
 }
 async function checked<T>(signal:AbortSignal,fn:()=>PromiseLike<T>):Promise<T> {
  const before=await verify(signal);
  const value=await fn();
  if(await verify(signal)!==before)throw Error("UNCONFIRMED");
  return value;
 }
 async function rpc(name:string,args:Record<string,unknown>,signal:AbortSignal) {
  return checked(signal,async()=>{const {data,error}=await supabase.rpc(name,args).abortSignal(signal);if(error)throw error;return data as unknown});
 }
 async function pages<T>(name:string,args:Record<string,unknown>,parse:(v:unknown)=>T,key:(v:T)=>string,signal:AbortSignal) {
  const items:T[]=[];const seen=new Set<string>();let cursor:string|null=null;
  for(let i=0;i<100;i++){
   const p: {items:T[];nextCursor:string|null}=parsePage<T>(await rpc(name,{...args,p_after:cursor,p_limit:100},signal),parse);
   for(const item of p.items){const k=key(item);if(seen.has(k))throw Error("INVALID_CONTRACT");seen.add(k);items.push(item)}
   if(p.nextCursor===null)return items;
   if(!p.items.length||p.nextCursor!==key(p.items[p.items.length-1])||(cursor!==null&&p.nextCursor<=cursor))throw Error("INVALID_CONTRACT");
   cursor=p.nextCursor;
  }
  throw Error("CATALOGUE_LIMIT");
 }
 const rooms=(schoolId:string,signal:AbortSignal)=>pages("schoolnet_school_room_catalog",{p_school_id:schoolId},v=>parseRoom(v,schoolId),v=>v.id,signal);
 return {
  schools:signal=>checked(signal,async()=>{const [list,aff]=await Promise.all([getAdminSchools(),getActiveSchoolAdmins()]);return filterSchoolsForLocalAdmin(list,aff,userId).map(s=>({id:s.id,name:s.name,code:s.code}))}),
  years:(schoolId,signal)=>checked(signal,async()=>{const cat=await getLocalSchoolClassCatalog(schoolId);return cat.school_years.map(y=>({id:y.id,name:y.name,isCurrent:y.is_current}))}),
  rooms,
  async plan(schoolId,yearId,signal){
   const args={p_school_id:schoolId,p_year_id:yearId};
   const [r,o,s]=await Promise.all([rooms(schoolId,signal),pages("schoolnet_school_slot_options",args,parseOption,v=>v.linkId,signal),pages("schoolnet_school_slot_catalog",args,v=>parseSlot(v,schoolId,yearId),v=>v.id,signal)]);
   return {rooms:r,options:o,slots:s};
  },
  async writeRoom(schoolId,c:RoomCommand,signal){
   const args={p_school_id:schoolId};
   let result:unknown;
   if(c.action==="set_active")result=await rpc("schoolnet_school_room_set_active",{...args,p_room_id:c.room.id,p_expected_version:c.room.version,p_active:c.active},signal);
   else {
    const draft={p_name:c.draft.name,p_capacity:c.draft.capacity,p_notes:c.draft.notes};
    result=await rpc(c.action==="create"?"schoolnet_school_room_create":"schoolnet_school_room_update",{...args,...draft,...(c.action==="update"?{p_room_id:c.room.id,p_expected_version:c.room.version}:{})},signal);
   }
   confirmRoom(result,schoolId,c);
  },
  async writeSlot(schoolId,yearId,c:SlotCommand,signal){
   const args={p_school_id:schoolId,p_year_id:yearId};
   let result:unknown;
   if(c.action==="set_active")result=await rpc("schoolnet_school_slot_set_active",{...args,p_slot_id:c.slot.id,p_expected_version:c.slot.version,p_active:c.active},signal);
   else{
    const draft={p_link_id:c.draft.linkId,p_day:c.draft.day,p_starts_at:c.draft.startsAt,p_ends_at:c.draft.endsAt,p_room_id:c.draft.roomId,p_notes:c.draft.notes};
    result=await rpc(c.action==="create"?"schoolnet_school_slot_create":"schoolnet_school_slot_update",{...args,...draft,...(c.action==="update"?{p_slot_id:c.slot.id,p_expected_version:c.slot.version}:{})},signal);
   }
   confirmSlot(result,schoolId,yearId,c);
  }
 };
}
