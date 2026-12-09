import {lazy,Suspense} from "react";
import {Navigate} from "react-router-dom";
import {useAuth} from "@/lib/auth/AuthProvider";
import {canOpenR25Ui} from "../lib/r25PublicationUiApi";
import type {R25Role} from "../lib/r25PublicationUiModel";
const Config=lazy(()=>import("./R25PublicationConfiguration"));
const Family=lazy(()=>import("./R25FamilyBulletins"));
const fallback:Record<R25Role,string>={admin:"/app/admin/schools",school_admin:"/app/school/grading-settings",parent:"/app/parent/report-cards",student:"/app/student/report-cards"};
export default function R25PublicationGate({role}:{role:R25Role}){
 const {user,loading}=useAuth();
 if(loading)return <p role="status" className="sn-card p-6">Vérification du compte…</p>;
 if(!user||!canOpenR25Ui(user,role))return <Navigate replace to={fallback[role]}/>;
 const key=user.id+"|"+role;
 return <Suspense fallback={<p role="status" className="sn-card p-6">Chargement…</p>}>{role==="admin"||role==="school_admin"?<Config key={key} viewer={user} role={role}/>:<Family key={key} viewer={user} role={role}/>}</Suspense>;
}
