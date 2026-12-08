import {useMemo} from "react";
import {useAuth} from "@/lib/auth/AuthProvider";
import {areSchoolAssignmentsReadOnly} from "@/features/schools/lib/schoolAssignmentWritePolicy";
import {createSchoolTimetableTransport} from "../lib/schoolTimetableApi";
import {SCHOOL_TIMETABLE_RELEASED} from "../lib/schoolTimetableRelease";
import SchoolTimetableWorkspace from "../components/SchoolTimetableWorkspace";

export default function LocalSchoolTimetablePage({mode}:{mode:"rooms"|"timetable"}){
 const {user,loading}=useAuth();
 const transport=useMemo(()=>createSchoolTimetableTransport(user?.id??""),[user?.id]);
 if(loading)return <p className="sn-card p-5">Vérification de la session…</p>;
 if(!user?.id||user.isDemo||user.role!=="school_admin"||!SCHOOL_TIMETABLE_RELEASED||areSchoolAssignmentsReadOnly())return <section className="sn-card p-5"><h1 className="font-bold text-lg">Module en attente d'activation</h1><p className="text-sm text-slate-600 mt-2">La gestion des salles et des emplois du temps scolaires sera accessible après validation de son installation.</p></section>;
 return <SchoolTimetableWorkspace key={user.id+"|"+mode} mode={mode} transport={transport}/>;
}
