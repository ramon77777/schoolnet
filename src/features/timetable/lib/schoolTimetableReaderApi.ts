import {supabase} from "@/lib/supabaseClient";
import {areSchoolAssignmentsReadOnly} from "@/features/schools/lib/schoolAssignmentWritePolicy";
import {SCHOOL_TIMETABLE_RELEASED} from "./schoolTimetableRelease";
import {parseReaderContext,parseReaderPage,type ReaderRole,type ReaderSlot,type ReaderTransport} from "./schoolTimetableReaderModel";

export function createSchoolTimetableReader(userId:string,role:ReaderRole):ReaderTransport{
 async function token(signal:AbortSignal){
  if(signal.aborted||!SCHOOL_TIMETABLE_RELEASED||areSchoolAssignmentsReadOnly())throw Error("UNAVAILABLE");
  const {data,error}=await supabase.auth.getSession();
  if(error||!data.session||data.session.user.id!==userId||signal.aborted)throw Error("UNAVAILABLE");
  return data.session.access_token;
 }
 async function rpc(name:string,args:Record<string,unknown>,signal:AbortSignal,before:string){
  if(await token(signal)!==before)throw Error("UNAVAILABLE");
  const {data,error}=await supabase.rpc(name,args).abortSignal(signal);
  if(error)throw error;
  if(await token(signal)!==before)throw Error("UNAVAILABLE");
  return data as unknown;
 }
 return {
  async context(signal){
   const before=await token(signal);
   return parseReaderContext(await rpc("schoolnet_school_timetable_context",{},signal,before),role);
  },
  async slots(childId,signal){
   if((role==="parent")!==(childId!==null))throw Error("INVALID_SCOPE");
   const before=await token(signal);let cursor:string|null=null;
   const rows:ReaderSlot[]=[];const seen=new Set<string>();
   for(let i=0;i<100;i++){
    const page:{items:ReaderSlot[];nextCursor:string|null}=parseReaderPage(await rpc("schoolnet_school_my_timetable",{p_student_id:childId,p_after:cursor,p_limit:100},signal,before),role,childId);
    for(const s of page.items){if(seen.has(s.id))throw Error("INVALID_READER_RESPONSE");seen.add(s.id);rows.push(s)}
    if(page.nextCursor===null)return rows;
    if(!page.items.length||page.items[page.items.length-1].id!==page.nextCursor||(cursor!==null&&page.nextCursor<=cursor))throw Error("INVALID_READER_RESPONSE");
    cursor=page.nextCursor;
   }
   throw Error("CATALOGUE_LIMIT");
  }
 };
}
