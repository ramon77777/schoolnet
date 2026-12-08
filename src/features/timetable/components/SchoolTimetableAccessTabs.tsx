import {useMemo,useState,type ReactNode} from "react";
import {useAuth} from "@/lib/auth/AuthProvider";
import {areSchoolAssignmentsReadOnly} from "@/features/schools/lib/schoolAssignmentWritePolicy";
import {SCHOOL_TIMETABLE_RELEASED} from "../lib/schoolTimetableRelease";
import {createSchoolTimetableReader} from "../lib/schoolTimetableReaderApi";
import type {ReaderRole} from "../lib/schoolTimetableReaderModel";
import SchoolTimetableReaderWorkspace from "./SchoolTimetableReaderWorkspace";
function EnabledTabs({userId,role,legacy}:{userId:string;role:ReaderRole;legacy:ReactNode}){
 const [tab,setTab]=useState<"school"|"legacy">("school");
 const transport=useMemo(()=>createSchoolTimetableReader(userId,role),[userId,role]);
 return <div className="space-y-4"><nav aria-label="Type d'emploi du temps" className="sn-card flex flex-wrap gap-2 p-3"><button className={tab==="school"?"sn-btn-primary":"sn-btn-ghost"} aria-pressed={tab==="school"} onClick={()=>setTab("school")}>Emploi du temps scolaire</button><button className={tab==="legacy"?"sn-btn-primary":"sn-btn-ghost"} aria-pressed={tab==="legacy"} onClick={()=>setTab("legacy")}>Cours libres (V1)</button></nav>{tab==="school"?<SchoolTimetableReaderWorkspace role={role} transport={transport}/>:legacy}</div>;
}
export default function SchoolTimetableAccessTabs({role,legacy}:{role:ReaderRole;legacy:ReactNode}){
 const {user,loading}=useAuth();
 // Closed release: exact old page, no new API calls and no new tab.
 if(!SCHOOL_TIMETABLE_RELEASED||areSchoolAssignmentsReadOnly())return <>{legacy}</>;
 if(loading)return <p className="sn-card p-5">Vérification de la session…</p>;
 if(!user||user.role!==role||user.isDemo)return <p className="sn-card p-5">Accès scolaire non disponible.</p>;
 return <EnabledTabs key={user.id+"|"+role} userId={user.id} role={role} legacy={legacy}/>;
}
