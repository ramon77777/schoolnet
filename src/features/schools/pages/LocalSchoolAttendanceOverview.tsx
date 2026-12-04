import { useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import { useAuth } from "@/lib/auth/AuthProvider";
import { getActiveSchoolAdmins, getAdminSchools, type SchoolRecord }
  from "@/features/schools/lib/schoolManagementApi";
import { filterSchoolsForLocalAdmin, type SchoolPedagogyOverview }
  from "@/features/schools/lib/schoolPedagogyOverview";
import { getLocalSchoolPedagogyOverview }
  from "@/features/schools/lib/schoolPedagogyApi";
import { getSchoolAttendanceOverview, schoolAttendanceRpcPending }
  from "@/features/schools/lib/schoolAttendanceOverviewApi";
import { schoolAttendanceTotals, type SchoolAttendanceOverview }
  from "@/features/schools/lib/schoolAttendanceOverviewModel";

type Phase = "idle" | "loading" | "ready" | "pending" | "error";

function Stat({ title, value, description }: {
 title: string; value: string | number; description: string;
}) {
 return <article className="rounded-2xl border border-slate-200 bg-white p-4 shadow-sm">
  <p className="text-xs font-bold uppercase tracking-wide text-slate-500">{title}</p>
  <p className="mt-2 text-3xl font-extrabold tabular-nums text-slate-950">{value}</p>
  <p className="mt-1 text-xs leading-5 text-slate-600">{description}</p>
 </article>;
}

export default function LocalSchoolAttendanceOverview() {
 const auth = useAuth();
 const key = !auth.loading && auth.user?.id && auth.user.role === "school_admin" && !auth.user.isDemo
  ? auth.user.id : "unauthorized";
 return <AttendanceOverview key={key} user={auth.user} loading={auth.loading}/>;
}

function AttendanceOverview({user, loading:authLoading}: Pick<ReturnType<typeof useAuth>, "user" | "loading">) {
 const allowed=Boolean(!authLoading && user?.id && user.role==="school_admin" && !user.isDemo);
 const [schools,setSchools]=useState<SchoolRecord[]>([]);
 const [schoolsFor,setSchoolsFor]=useState("");
 const [schoolId,setSchoolId]=useState("");
 const [schoolsError,setSchoolsError]=useState(false);
 const [pedagogy,setPedagogy]=useState<SchoolPedagogyOverview|null>(null);
 const [pedagogyFor,setPedagogyFor]=useState("");
 const [pedagogyPhase,setPedagogyPhase]=useState<Phase>("idle");
 const [attendance,setAttendance]=useState<SchoolAttendanceOverview|null>(null);
 const [attendanceFor,setAttendanceFor]=useState("");
 const [attendancePhase,setAttendancePhase]=useState<Phase>("idle");
 const [schoolYear,setSchoolYear]=useState("");
 const [revision,setRevision]=useState(0);
 const available=allowed && schoolsFor===user?.id ? schools : [];
 const selectedSchool=available.find(s=>s.id===schoolId)??null;
 const selectedSchoolId=selectedSchool?.id;
 const requestKey=allowed && selectedSchoolId && user?.id
  ? user.id+"|"+selectedSchoolId+"|"+revision : "";

 useEffect(()=>{
  if(!allowed || !user?.id)return;
  const uid=user.id;let cancelled=false;
  void Promise.all([getAdminSchools(),getActiveSchoolAdmins()])
   .then(([all,members])=>{
    if(cancelled)return;
    const list=filterSchoolsForLocalAdmin(all,members,uid);
    setSchools(list);setSchoolsFor(uid);
    setSchoolId(prev=>list.some(s=>s.id===prev)?prev:list[0]?.id??"");
    setSchoolsError(false);
   }).catch(()=>{
    if(cancelled)return;
    setSchools([]);setSchoolsFor(uid);setSchoolId("");setSchoolsError(true);
   });
  return()=>{cancelled=true;};
 },[allowed,user?.id]);

 useEffect(()=>{
  if(!selectedSchoolId||!requestKey)return;
  let cancelled=false;
  const key=requestKey,id=selectedSchoolId;
  // Pending state is derived from the request key; old responses stay hidden.
  void getLocalSchoolPedagogyOverview(id).then(data=>{
   if(cancelled)return;
   if(data.schoolId!==id)throw Error("Établissement invalide.");
   setPedagogy(data);setPedagogyFor(key);setPedagogyPhase("ready");
  }).catch(()=>{
   if(cancelled)return;
   setPedagogy(null);setPedagogyFor(key);setPedagogyPhase("error");
  });
  void getSchoolAttendanceOverview(id).then(data=>{
   if(cancelled)return;
   setAttendance(data);setAttendanceFor(key);setAttendancePhase("ready");
  }).catch((err:unknown)=>{
   if(cancelled)return;
   setAttendance(null);setAttendanceFor(key);
   setAttendancePhase(schoolAttendanceRpcPending(err)?"pending":"error");
  });
  return()=>{cancelled=true;};
 },[requestKey,selectedSchoolId]);

 const schoolOverview=pedagogyFor===requestKey && pedagogyPhase==="ready"
   && pedagogy?.schoolId===schoolId ? pedagogy : null;
 const attendanceOverview=attendanceFor===requestKey &&
   attendancePhase==="ready" && attendance?.schoolId===schoolId
   ? attendance : null;
 const years=useMemo(()=>Array.from(new Set(
   schoolOverview?.classes.map(c=>c.schoolYear)??[]
 )).sort((a,b)=>b.localeCompare(a,"fr")),[schoolOverview]);
 const year=years.includes(schoolYear)?schoolYear:years[0]??"";
 const classes=schoolOverview?.classes.filter(c=>c.schoolYear===year)??[];
 const allowedClassIds=new Set(schoolOverview?.classes.map(c=>c.id)??[]);
 const attendanceByClass=new Map(
  (attendanceOverview?.classes??[]).filter(c=>allowedClassIds.has(c.classId))
   .map(c=>[c.classId,c])
 );
 const totals=attendanceOverview?schoolAttendanceTotals({
  ...attendanceOverview,classes:attendanceOverview.classes.filter(c=>allowedClassIds.has(c.classId))
 }):null;
 const pending=attendanceFor===requestKey && attendancePhase==="pending";
 const denied=attendanceFor===requestKey && attendancePhase==="error";

 return <main className="space-y-5 pb-10">
  <header className="sn-card bg-gradient-to-r from-white via-blue-50 to-indigo-100 p-6 md:p-8">
   <p className="text-xs font-extrabold uppercase tracking-widest text-indigo-700">
    SCHOOLNET V2 · S4-D.1 · VIE SCOLAIRE
   </p>
   <h1 className="mt-2 text-2xl font-extrabold text-slate-950">Suivi des présences officielles</h1>
   <p className="mt-2 max-w-3xl text-sm leading-6 text-slate-700">
    Consultez les séances d'appel et les présences enregistrées par classe.
    Cette synthèse en lecture seule ne crée ni ne modifie les appels, ne publie aucun bulletin et ne révèle aucune donnée nominative.
   </p>
   <div className="mt-4"><Link to="/app/school/pedagogy"
    className="sn-btn-ghost inline-flex">← Pilotage pédagogique</Link></div>
  </header>

  {!authLoading && !allowed && <p role="alert" className="sn-card p-5 text-red-700">
   Accès réservé à l'administrateur d'établissement authentifié.
  </p>}

  {allowed && <section className="sn-card space-y-3 p-5">
   <label htmlFor="school-attendance-select"
    className="block text-sm font-semibold text-slate-800">Établissement autorisé</label>
   <select id="school-attendance-select" className="sn-input w-full md:max-w-xl"
    value={selectedSchool?.id??""} disabled={schoolsFor!==user?.id||!available.length}
    onChange={e=>{setSchoolId(e.target.value);setSchoolYear("");setRevision(v=>v+1);}}>
    {!available.length&&<option value="">Aucun établissement autorisé</option>}
    {available.map(s=><option key={s.id} value={s.id}>{s.name} — {s.code}</option>)}
   </select>
   {schoolsFor!==user?.id&&<p role="status">Vérification des habilitations…</p>}
   {schoolsError&&<p role="alert" className="text-sm text-red-700">
    Impossible de vérifier les établissements autorisés.
   </p>}
  </section>}

  {allowed && selectedSchool && <>
   <div className="flex items-center justify-between gap-3">
    <h2 className="text-lg font-bold">Tableau de suivi</h2>
    <button className="sn-btn-ghost" type="button"
     onClick={()=>setRevision(v=>v+1)}>↻ Actualiser</button>
   </div>
   {pedagogyFor!==requestKey &&
    <p role="status" className="sn-card p-5">Chargement des classes autorisées…</p>}
   {pedagogyFor===requestKey&&pedagogyPhase==="error"&&
    <p role="alert" className="sn-card p-5 text-red-700">
     Impossible de consulter les classes de cet établissement. Aucune autre donnée n'est présentée.
    </p>}
   {schoolOverview && <>
    {pending && <p role="status" className="sn-card border border-amber-200 p-5 text-amber-900">
     Les classes officielles sont disponibles. Le service sécurisé des statistiques de
     présences attend son activation SQL : aucun chiffre de présence n'est inventé.
    </p>}
    {denied&&<p role="alert" className="sn-card p-5 text-red-700">
     Statistiques indisponibles ou accès révoqué. Aucun détail individuel n'est accessible.
    </p>}
    {!pending&&!denied&&!attendanceOverview&&
     <p role="status" className="sn-card p-5">Vérification des statistiques de présences…</p>}
    {attendanceOverview && totals && totals.closedSessions + totals.unfinishedSessions + totals.cancelledSessions === 0 &&
     <p role="status" className="sn-card border border-blue-100 bg-blue-50 p-4 text-sm text-slate-700">
      Aucune séance d'appel enregistrée pour les classes officielles de cet établissement.
      Les présences historiques des classes libres ne sont pas reprises.
     </p>}
    {attendanceOverview&&<section className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4"
     aria-label="Statistiques agrégées des présences">
     <Stat title="Séances clôturées" value={totals?.closedSessions??0}
      description="Séances scolaires finalisées, toutes classes confondues."/>
     <Stat title="Présences enregistrées" value={totals?.presentMarks??0}
      description="Marquages « présent » dans les séances clôturées."/>
     <Stat title="Absences enregistrées" value={totals?.absentMarks??0}
      description="Marquages « absent » dans les séances clôturées."/>
     <Stat title="Retards enregistrés" value={totals?.lateMarks??0}
      description="Marquages « retard » dans les séances clôturées."/>
    </section>}
    <section className="sn-card space-y-4 p-5">
     <div className="flex flex-wrap items-center justify-between gap-3">
      <div>
       <h2 className="text-lg font-bold">Classes de l'établissement</h2>
       <p className="text-xs text-slate-500">Les classes proviennent du référentiel scolaire autorisé.</p>
      </div>
      {years.length>0&&<select aria-label="Année scolaire" value={year}
       className="sn-input max-w-xs" onChange={e=>setSchoolYear(e.target.value)}>
       {years.map(y=><option key={y} value={y}>{y}</option>)}
      </select>}
     </div>
     {classes.length===0&&<p role="status" className="text-sm text-slate-600">
      Aucune classe officielle pour cette année scolaire.
     </p>}
     <div className="grid gap-3 lg:grid-cols-2">
     {classes.map(c=>{
      const attendanceRow=attendanceByClass.get(c.id);
      return <article key={c.id} className="rounded-xl border border-slate-200 p-4">
       <div className="flex flex-wrap items-center justify-between gap-2">
        <h3 className="font-bold text-slate-950">{c.name}</h3>
        <span className="text-xs text-slate-500">{c.levelName}</span>
       </div>
       <p className="mt-2 text-sm text-slate-700">
        {c.studentsAssigned} élève(s) affecté(s) · {c.teachersAssigned} enseignant(s)
       </p>
       {attendanceOverview&&attendanceRow ?
        <div className="mt-3 grid grid-cols-2 gap-2 text-sm">
         <p>Séances clôturées : <strong>{attendanceRow.closedSessions}</strong></p>
         <p>Séances en cours : <strong>{attendanceRow.unfinishedSessions}</strong></p>
         <p>Séances annulées : <strong>{attendanceRow.cancelledSessions}</strong></p>
         <p>Présences : <strong>{attendanceRow.presentMarks}</strong></p>
         <p>Absences : <strong>{attendanceRow.absentMarks}</strong></p>
         <p>Retards : <strong>{attendanceRow.lateMarks}</strong></p>
         <p>Dernière clôture : <strong>{attendanceRow.lastClosedOn??"Aucune"}</strong></p>
        </div>
        : <p className="mt-3 text-sm font-semibold text-amber-800">
         Présences non disponibles — aucun zéro présumé.
        </p>}
      </article>;
     })}
     </div>
     <p className="text-xs leading-5 text-slate-600">
      Les comptes de présences, absences et retards représentent des marquages par séance
      clôturée, et non le nombre d'élèves distincts. Une absence non enregistrée
      n'est jamais assimilée à une présence ou à un zéro.
     </p>
    </section>
   </>}
  </>}
 </main>;
}
