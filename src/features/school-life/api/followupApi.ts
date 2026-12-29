import {supabase} from "@/lib/supabaseClient";
import {FOLLOWUP_RELEASED} from "../lib/followupRelease";
import {validatedMetrics,type Metrics} from "../lib/followupExport";
export type Stage="all"|"submitted"|"instruction"|"decision"|"appeal"|"final_decision";
export type Kind="instruction"|"measure"|"appeal"|"family";
export type TaskState="open"|"done"|"cancelled";
export type TaskAction="create"|"reschedule"|"complete"|"cancel";
export type Filters={school:string;classId:string;stage:Stage};
export type CaseRow={
 incident_id:string;school_id:string;class_id:string;student_name:string;school_name:string;class_name:string;occurred_on:string;
 incident_state:"submitted"|"taken_in_charge";instruction_state:string|null;decision_state:string|null;appeal_state:string|null;stage:Exclude<Stage,"all">;
 notification_count:number;read_count:number;withdrawn_count:number;tasks_open:number;tasks_today:number;tasks_overdue:number;tasks_done:number;tasks_cancelled:number;next_due_on:string|null;journal_ok:boolean;
};
export type DashboardData={as_of:string;metrics:Metrics;rows:CaseRow[];schools:{school_id:string;school_name:string}[];classes:{class_id:string;class_name:string;school_id:string}[]};
export type TaskEvent={version:number;action:TaskAction;state_after:TaskState;due_on:string;reason:string|null;occurred_at:string};
export type Task={id:string;kind:Kind;due_on:string;state:TaskState;row_version:number;created_at:string;updated_at:string;events:TaskEvent[]};
export type TaskData={incident_id:string;as_of:string;year_ends_on:string;allowed_kinds:Kind[];open_kinds:Kind[];total:number;tasks:Task[]};
const record=(v:unknown):v is Record<string,unknown>=>v!==null&&typeof v==="object"&&!Array.isArray(v);
async function rpc(name:string,args:Record<string,unknown>){
 if(!FOLLOWUP_RELEASED)throw new Error("Module indisponible.");
 const {data,error}=await supabase.rpc(name,args);if(error)throw error;
 if(!record(data))throw new Error("Réponse non confirmée.");
 return data;
}
export async function loadDashboard(f:Filters,offset=0,limit=30):Promise<DashboardData>{
 const d=await rpc("schoolnet_s6e_dashboard",{p_school_id:f.school||null,p_class_id:f.classId||null,p_stage:f.stage,p_limit:limit,p_offset:offset});
 if(!validatedMetrics(d.metrics)||typeof d.as_of!=="string"||!Array.isArray(d.rows)||!Array.isArray(d.schools)||!Array.isArray(d.classes)||d.rows.some(x=>!record(x)||typeof x.incident_id!=="string"||typeof x.journal_ok!=="boolean"))throw new Error("Synthèse non confirmée.");
 return d as unknown as DashboardData;
}
export async function loadTasks(id:string,offset=0):Promise<TaskData>{
 const d=await rpc("schoolnet_s6e_task_get",{p_incident_id:id,p_limit:20,p_offset:offset});
 if(d.incident_id!==id||typeof d.as_of!=="string"||typeof d.year_ends_on!=="string"||!Array.isArray(d.allowed_kinds)||!Array.isArray(d.open_kinds)||!Array.isArray(d.tasks)||!Number.isSafeInteger(d.total))throw new Error("Suivi non confirmé.");
 return d as unknown as TaskData;
}
export async function taskCommand(id:string,taskId:string,operationId:string,action:TaskAction,version:number,fields:{kind?:Kind;due_on?:string;reason?:string}={}){
 const d=await rpc("schoolnet_s6e_task_command",{p_incident_id:id,p_task_id:taskId,p_operation_id:operationId,p_action:action,p_expected_version:version,p_kind:fields.kind??null,p_due_on:fields.due_on??null,p_reason:fields.reason??null});
 if(d.id!==taskId||!Number.isSafeInteger(d.row_version)||!["open","done","cancelled"].includes(String(d.state)))throw new Error("Opération non confirmée.");
 return d;
}
