import {useEffect,useState} from "react";
import {readClassPrincipal,setClassPrincipal,type ClassPrincipalStatus} from "../lib/schoolClassPrincipalApi";

type Props={schoolId:string;classId:string;yearId:string;readOnly:boolean;busy:boolean};

export default function ClassPrincipalPanel(props:Props){
 const [revision,setRevision]=useState(0);
 return <PrincipalContent key={revision} {...props} reload={()=>setRevision(v=>v+1)}/>;
}
function PrincipalContent({schoolId,classId,yearId,readOnly,busy,reload}:Props&{reload:()=>void}){
 const [status,setStatus]=useState<ClassPrincipalStatus|null>(null);
 const [phase,setPhase]=useState<"loading"|"ready"|"pending"|"error">("loading");
 const [choice,setChoice]=useState("");
 const [reason,setReason]=useState("");
 const [saving,setSaving]=useState(false);
 const [error,setError]=useState("");
 useEffect(()=>{
  let cancelled=false;
  void readClassPrincipal(schoolId,classId,yearId).then(result=>{
   if(cancelled)return;
   setStatus(result);setPhase("ready");
  }).catch((cause:unknown)=>{
   if(cancelled)return;
   const e=cause as {code?:string};
   setPhase(e?.code==="PGRST202"||e?.code==="42883"?"pending":"error");
  });
  return ()=>{cancelled=true;};
 },[schoolId,classId,yearId]);
 const current=status?.current??null;
 const canWrite=phase==="ready"&&status!==null&&!readOnly&&!busy&&!saving&&reason.trim().length>=3&&reason.trim().length<=500;
 async function change(teacherId:string|null){
  if(!canWrite||!status)return;
  if(teacherId!==null&&!status.eligibleTeachers.some(t=>t.id===teacherId))return;
  if(teacherId===null&&!status.current)return;
  if(!window.confirm(teacherId===null?"Révoquer ce mandat de professeur principal ?":"Confirmer cette désignation pour la classe et l'année sélectionnées ?"))return;
  setSaving(true);setError("");
  try{await setClassPrincipal(schoolId,classId,teacherId,status.current?.id??null,reason);reload();}
  catch(cause){const e=cause as {code?:string};setError(e?.code==="40001"?"Le mandat a changé. Actualisez avant de réessayer.":"Action non confirmée. Vérifiez vos habilitations et actualisez.");}
  finally{setSaving(false);}
 }
 return <section className="sn-card space-y-4 p-5 md:p-6">
  <div className="flex flex-wrap items-start justify-between gap-3">
   <div>
    <p className="text-xs font-semibold uppercase tracking-widest text-indigo-700">Coordination pédagogique</p>
    <h2 className="mt-1 text-lg font-bold text-slate-950">Professeur principal de la classe</h2>
    <p className="mt-1 text-sm text-slate-600">Mandat distinct pour cette classe et cette année. Il ne modifie aucune note, aucun coefficient ni aucun bulletin.</p>
   </div>
   <button type="button" className="sn-btn-ghost" disabled={saving} onClick={reload}>Actualiser</button>
  </div>
  {phase==="loading"&&<p role="status" className="text-sm text-slate-600">Chargement du mandat…</p>}
  {phase==="pending"&&<p role="status" className="text-sm text-slate-600">Fonction non activée sur cet environnement.</p>}
  {phase==="error"&&<p role="alert" className="text-sm text-red-700">Impossible de consulter ce mandat.</p>}
  {phase==="ready"&&status&&<>
   <div className="rounded-xl border border-slate-200 bg-slate-50 p-4">
    <p className="text-sm font-semibold">{current?.teacherName??"Aucun professeur principal désigné"}</p>
    {current&&<p className="mt-1 text-xs text-slate-600">{current.effective?"Mandat actif":"Mandat suspendu — nouvelle désignation requise"}</p>}
   </div>
   {readOnly&&<p className="text-xs text-slate-600">Aperçu en lecture seule : la désignation et la révocation seront disponibles depuis le build officiel autorisé.</p>}
   <div className="grid gap-3 md:grid-cols-2">
    <div className="space-y-2">
     <label className="block text-sm font-semibold" htmlFor="class-principal-teacher">Enseignant affecté à la classe</label>
     <select className="sn-input w-full" id="class-principal-teacher" value={choice} disabled={readOnly||saving||busy} onChange={e=>setChoice(e.target.value)}>
      <option value="">Sélectionner un enseignant</option>
      {status.eligibleTeachers.map(t=><option key={t.id} value={t.id}>{t.name}</option>)}
     </select>
    </div>
    <div className="space-y-2">
     <label className="block text-sm font-semibold" htmlFor="class-principal-reason">Motif de désignation ou de retrait</label>
     <input className="sn-input w-full" id="class-principal-reason" maxLength={500} value={reason} disabled={readOnly||saving||busy} onChange={e=>setReason(e.target.value)} placeholder="Décision de l'établissement"/>
    </div>
   </div>
   <div className="flex flex-wrap gap-2">
    <button type="button" className="sn-btn-primary" disabled={!canWrite||!choice} onClick={()=>void change(choice)}>{current?"Renouveler ou remplacer le mandat":"Désigner le professeur principal"}</button>
    {current&&<button type="button" className="sn-btn-ghost" disabled={!canWrite} onClick={()=>void change(null)}>Révoquer le mandat</button>}
   </div>
   {error&&<p role="alert" className="text-sm text-red-700">{error}</p>}
   <details className="text-sm">
    <summary className="cursor-pointer font-semibold">Historique des désignations ({status.history.length})</summary>
    {status.history.length===0?<p className="mt-2 text-slate-600">Aucune désignation enregistrée.</p>:status.history.map(h=><div className="mt-2 rounded-lg border border-slate-200 p-3" key={h.id}>
     <p className="font-medium">{h.teacherName} · {h.revokedAt?"Révoqué":"Non révoqué"}</p>
     <p className="text-xs text-slate-600">{new Date(h.grantedAt).toLocaleString("fr-CI")} — {h.grantReason}</p>
     {h.revokeReason&&<p className="text-xs text-slate-600">Retrait : {h.revokeReason}</p>}
    </div>)}
   </details>
  </>}
 </section>;
}
