import {lazy,Suspense} from "react";
import {Navigate} from "react-router-dom";
import {useAuth} from "@/lib/auth/AuthProvider";
import {canOpenR25Ui} from "../lib/r25PublicationUiApi";
import type {R25Role} from "../lib/r25PublicationUiModel";
const Config=lazy(()=>import("./R25PublicationConfiguration"));
const Family=lazy(()=>import("./R25FamilyBulletins"));
const Operator=lazy(()=>import("./R25OperatorPublication"));
const Administration=lazy(()=>import("./R25AdminPublication"));
const Pedagogical=lazy(()=>import("./R25PedagogicalWorkspace"));
const fallback:Record<R25Role,string>={admin:"/app/admin/schools",school_admin:"/app/school/grading-settings",parent:"/app/parent/report-cards",student:"/app/student/report-cards",teacher:"/app/teacher/bulletin-preparation"};
export default function R25PublicationGate({role,operator=false,administration=false,pedagogical=false}:{role:R25Role;operator?:boolean;administration?:boolean;pedagogical?:boolean}){
 const {user,loading}=useAuth();
 if(loading)return <p role="status" className="sn-card p-6">Vérification du compte…</p>;
 if(!user||!canOpenR25Ui(user,role)||(operator&&role!=="school_admin")||(administration&&role!=="admin")||(operator&&administration)||(pedagogical&&(operator||administration||!["teacher","school_admin"].includes(role)))||(role==="teacher"&&!pedagogical))return <Navigate replace to={fallback[role]}/>;
 const key=user.id+"|"+role;
 return <Suspense fallback={<p role="status" className="sn-card p-6">Chargement…</p>}>{pedagogical?<Pedagogical key={key+"|pedagogical"} viewer={user}/>:administration?<Administration key={key+"|administration"} viewer={user}/>:operator?<Operator key={key+"|operator"} viewer={user}/>:role==="admin"||role==="school_admin"?<Config key={key} viewer={user} role={role}/>:role==="parent"||role==="student"?<Family key={key} viewer={user} role={role}/>:null}</Suspense>;
}
