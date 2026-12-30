import {operationalR25Enabled} from "@/features/official-documents/lib/r25OperationalApi";
import PedagogicalBulletinLab from "@/features/official-documents/pages/PedagogicalBulletinLab";
import {isPedagogicalLab} from "@/features/official-documents/lib/pedagogicalBulletinLabApi";
import {Link,useSearchParams} from "react-router-dom";
import {useAuth} from "@/lib/auth/AuthProvider";
import {canOpenPublicationPilot} from "@/features/official-documents/lib/hostedPublicationApi";
import {CoordinationDraftPanel} from "@/features/official-documents/components/PedagogicalBulletinDraftPanels";
import {validDraftScope,type DraftScope} from "@/features/official-documents/lib/pedagogicalBulletinDraftModel";
export default function LocalSchoolBulletinConsultation(){
 const {user,loading}=useAuth();
 const [params]=useSearchParams();
 const scope:DraftScope={schoolId:params.get("schoolId")??"",schoolYearId:params.get("schoolYearId")??"",classId:params.get("classId")??"",periodId:params.get("periodId")??""};
 const allowed=!loading&&user?.id&&user.role==="school_admin"&&!user.isDemo&&validDraftScope(scope);
 if(isPedagogicalLab())return <PedagogicalBulletinLab/>;
 return <main className="space-y-5 pb-10">
  <header className="sn-card bg-gradient-to-r from-white via-blue-50 to-indigo-100 p-5 md:p-7"><p className="text-xs font-bold uppercase tracking-widest text-indigo-700">SCHOOLNET V2 · S4-G.4 · Établissement</p><h1 className="mt-2 text-2xl font-extrabold">Consultation des dossiers de bulletins</h1><p className="mt-2 text-sm text-slate-600">{operationalR25Enabled()?"Consultez les résultats, les visas par matière et les décisions pédagogiques. Le dossier historique et le nouveau circuit restent distincts.":"Consultez les résultats, approuvez les bulletins et vérifiez leur PDF. Seul le dossier de test habilité est accessible à ces opérations."} {operationalR25Enabled()?"La publication nominative aux familles se fait dans le dossier validé.":canOpenPublicationPilot(user,"school_admin")?"Consultez la rubrique Publication des bulletins pour connaître l’état de mise à disposition du spécimen.":"La publication aux familles est une opération distincte."}</p><Link className="sn-btn-ghost mt-3 inline-flex" to="/app/school/report-readiness">← Préparation des bulletins</Link></header>
  {allowed?<section className="sn-card space-y-4 p-5"><CoordinationDraftPanel key={[user.id,...Object.values(scope)].join("|")} scope={scope} teacher={false}/></section>:<p role="status" className="sn-card p-5">Sélectionnez un périmètre autorisé depuis Préparation des bulletins.</p>}
 </main>;
}
