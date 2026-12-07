import {lazy,Suspense} from "react";
import {Navigate} from "react-router-dom";
import {useAuth} from "@/lib/auth/AuthProvider";
import {canOpenPublicationPilot} from "../lib/hostedPublicationApi";
import type {PilotRole} from "../lib/hostedPublicationModel";
const Page=lazy(()=>import("./HostedPublicationPilotPage"));
export default function HostedPublicationPilotGate({viewerRole}:{viewerRole:PilotRole}){
 const {user,loading}=useAuth();
 if(loading)return <p role="status" className="sn-card p-6">Vérification du compte…</p>;
 if(!canOpenPublicationPilot(user,viewerRole))return <Navigate replace to={viewerRole==="school_admin"?"/app/school/report-readiness":viewerRole==="parent"?"/app/parent/report-cards":"/app/student/report-cards"}/>;
 return <Suspense fallback={<p role="status" className="sn-card p-6">Chargement des bulletins…</p>}><Page viewerRole={viewerRole}/></Suspense>;
}
