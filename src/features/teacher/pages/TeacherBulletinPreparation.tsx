import PedagogicalBulletinLab from "@/features/official-documents/pages/PedagogicalBulletinLab";
import {isPedagogicalLab} from "@/features/official-documents/lib/pedagogicalBulletinLabApi";
import {operationalR25Enabled} from "@/features/official-documents/lib/r25OperationalApi";
import {useEffect,useState} from "react";
import {Link} from "react-router-dom";
import {useAuth} from "@/lib/auth/AuthProvider";
import {readDraftTeacherCatalog,readPrincipalClasses} from "@/features/official-documents/lib/pedagogicalBulletinDraftApi";
import {SubjectDraftPanel,CoordinationDraftPanel} from "@/features/official-documents/components/PedagogicalBulletinDraftPanels";
import type {PrincipalClass} from "@/features/official-documents/lib/pedagogicalBulletinDraftModel";
import type {TeacherOfficialAveragesCatalog} from "../lib/teacherOfficialAveragesCatalogModel";

export default function TeacherBulletinPreparation(){
 const {user,loading}=useAuth();
 return loading?<p role="status">Vérification de la session…</p>:user?.id&&user.role==="teacher"&&!user.isDemo?(isPedagogicalLab()?<PedagogicalBulletinLab key={user.id}/>:<Workspace key={user.id}/>):<p role="alert">Accès enseignant réel requis.</p>;
}
function Workspace(){
 const [mode,setMode]=useState<"subject"|"principal">("subject");
 const [catalog,setCatalog]=useState<TeacherOfficialAveragesCatalog|null>(null);
 const [mandates,setMandates]=useState<PrincipalClass[]|null>(null);
 const [error,setError]=useState("");
 const [revision,setRevision]=useState(0);
 const [choice,setChoice]=useState("");
 const [periodChoice,setPeriodChoice]=useState("");
 useEffect(()=>{
  let active=true;
  void Promise.all([readDraftTeacherCatalog(),readPrincipalClasses()]).then(([c,m])=>{if(active){setCatalog(c);setMandates(m);}}).catch(()=>{if(active)setError("Impossible de vérifier vos affectations ou mandats.");});
  return()=>{active=false;};
 },[revision]);
 const assignments=catalog?.assignments??[];
 const assignment=mode==="subject"?(assignments.find(a=>a.assignmentId===choice)??null):null;
 const mandate=mode==="principal"?(mandates?.find(m=>m.id===choice)??null):null;
 const context=assignment??mandate;
 const periods=assignment?.periods??(mandate?assignments.find(a=>a.schoolId===mandate.schoolId&&a.classId===mandate.classId&&a.schoolYearId===mandate.schoolYearId)?.periods??[]:[]);
 const period=periods.find(p=>p.id===periodChoice)??periods[0];
 const scope=context&&period?{schoolId:context.schoolId,schoolYearId:context.schoolYearId,classId:context.classId,periodId:period.id}:null;
 return <main className="space-y-5 pb-10">
  <header className="sn-card bg-gradient-to-r from-white via-blue-50 to-indigo-100 p-5 md:p-7">
   <p className="text-xs font-bold uppercase tracking-widest text-indigo-700">SCHOOLNET V2 · S4-G.4</p><h1 className="mt-2 text-2xl font-extrabold">Préparation pédagogique des bulletins</h1>
   <p className="mt-2 text-sm text-slate-600">Préparez vos appréciations par matière et, si vous disposez d'un mandat, la synthèse générale de votre classe. Aucun bulletin officiel n'est émis ici.</p>
   <div className="mt-4 flex flex-wrap gap-2"><Link className="sn-btn-ghost" to="/app/teacher/report-cards">← Appréciations V1</Link><button className="sn-btn-ghost" type="button" onClick={()=>{setCatalog(null);setMandates(null);setError("");setRevision(n=>n+1);}}>Actualiser les habilitations</button></div>
  </header>
  <section className="sn-card p-5 space-y-4">
   <div className="flex flex-wrap gap-2">
    <button className={mode==="subject"?"sn-btn-primary":"sn-btn-ghost"} type="button" aria-pressed={mode==="subject"} onClick={()=>{setMode("subject");setChoice("");setPeriodChoice("");}}>Mes appréciations par matière</button>
    <button className={mode==="principal"?"sn-btn-primary":"sn-btn-ghost"} type="button" aria-pressed={mode==="principal"} onClick={()=>{setMode("principal");setChoice("");setPeriodChoice("");}}>Professeur principal</button>
   </div>
   {error?<p role="alert" className="text-red-700">{error}</p>:!catalog||!mandates?<p role="status">Vérification des affectations et mandats…</p>:<>
    {mode==="principal"&&mandates.length===0&&<p role="status" className="rounded-xl bg-slate-50 p-4 text-sm">Aucun mandat actif de professeur principal. Les appréciations de vos matières restent accessibles dans le premier onglet.</p>}
    <div className="grid gap-3 md:grid-cols-2">
     <label className="block space-y-1 text-sm font-semibold">{mode==="subject"?"Classe et matière affectées":"Classe sous mandat"}
      <select className="sn-input w-full" value={choice} onChange={e=>{setChoice(e.target.value);setPeriodChoice("");}}>
       <option value="">Sélectionner</option>
       {mode==="subject"?assignments.map(a=><option key={a.assignmentId} value={a.assignmentId}>{a.schoolName} · {a.schoolYearName} · {a.className} · {a.subjectName}</option>):mandates.map(m=><option key={m.id} value={m.id}>{m.schoolName} · {m.schoolYear} · {m.className}</option>)}
      </select>
     </label>
     <label className="block space-y-1 text-sm font-semibold">Période
      <select className="sn-input w-full" value={period?.id??""} disabled={!periods.length} onChange={e=>setPeriodChoice(e.target.value)}>
       {!periods.length&&<option value="">Aucune période</option>}{periods.map(p=><option key={p.id} value={p.id}>{p.name} ({p.code})</option>)}
      </select>
     </label>
    </div>
    {scope&&assignment&&<SubjectDraftPanel key={assignment.assignmentId+"|"+scope.periodId+"|"+revision} scope={scope} subjectId={assignment.subjectId}/>}
    {scope&&mandate&&<CoordinationDraftPanel key={mandate.id+"|"+scope.periodId+"|"+revision} scope={scope} teacher/>}
   </>}
  </section>
  <p className="text-xs text-slate-500">{operationalR25Enabled() ? "Les enseignants visent leurs matières. Le professeur principal soumet le dossier complet ; le responsable valide, produit le PDF et choisit les destinataires habilités. Aucun bulletin n’est publié automatiquement." : "Les appréciations V2 restent distinctes des anciens bulletins. Le professeur principal prépare le dossier ; le responsable contrôle le PDF. La publication opérationnelle est fermée."}</p>
 </main>;
}
