import {useEffect,useState} from "react";
import {type DraftScope} from "../lib/pedagogicalBulletinDraftModel";
import {type HostedIdentityAttendance} from "../lib/hostedIdentityAttendanceModel";
import {readHostedIdentityAttendance} from "../lib/hostedIdentityAttendanceApi";
const show=(v:string|number|null)=>v??"—";
const duration=(v:number|null)=>v===null?"—":Math.floor(v/60)+" h "+String(v%60).padStart(2,"0")+" min";
export default function HostedIdentityAttendancePanel({scope,studentId}:{scope:DraftScope;studentId:string}){
 const {schoolId,schoolYearId,classId,periodId}=scope;
 const [data,setData]=useState<HostedIdentityAttendance|null>(null);
 const [error,setError]=useState(false);
 const [revision,setRevision]=useState(0);
 useEffect(()=>{
  let active=true;
  void readHostedIdentityAttendance({schoolId,schoolYearId,classId,periodId},studentId).then(v=>{if(active){setData(v);setError(false);}}).catch(()=>{if(active){setData(null);setError(true);}});
  return()=>{active=false;};
 },[schoolId,schoolYearId,classId,periodId,studentId,revision]);
 const reload=()=>{setData(null);setError(false);setRevision(n=>n+1);};
 const i=data?.identity,a=data?.attendance;
 return <section className="rounded-lg border bg-white p-4 space-y-3">
  <header className="flex flex-wrap items-start justify-between gap-2"><div><h4 className="font-bold">Identification et assiduité de l’élève</h4><p className="text-xs text-slate-600">Aperçu des sources du bulletin pilote · aucune publication.</p></div><button type="button" className="sn-btn-ghost" onClick={reload}>Actualiser</button></header>
  {error?<p role="alert" className="text-sm text-red-700">Service indisponible ou accès non autorisé. Aucune donnée fictive affichée.</p>:!data||!i||!a?<p role="status" className="text-sm">Vérification des données…</p>:<>
   <dl className="grid grid-cols-1 sm:grid-cols-2 gap-2 text-sm">
    {[
     ["Nom et prénoms",show(i.fullName)],["Établissement",i.schoolName],["Classe",i.className],["Année scolaire",i.schoolYearName],["Période",i.periodName],
     ["Sexe (déclaré, non vérifié)",show(i.declaredGender)],["Numéro interne d’inscription",show(i.internalEnrollmentNumber)],["Matricule national","Non renseigné — source à établir"],
     ["Date de naissance","Non renseignée"],["Lieu de naissance","Non renseigné"],["Statut redoublant","Non renseigné"],
     ["Photo",i.photoState==="not_provided"?"Non renseignée":"Référence présente — vérification requise"]
    ].map(([label,value])=><div key={String(label)} className="rounded border p-2 min-w-0"><dt className="text-xs text-slate-600">{label}</dt><dd className="font-medium break-words">{value}</dd></div>)}
   </dl>
   <h5 className="font-semibold">Assiduité — séances observées</h5>
   <p className="text-xs text-slate-600">Données jusqu’au {data.asOf.split("-").reverse().join("/")} · {a.observedSessions} séance(s) exploitable(s) / {a.closedSessions} clôturée(s) · {a.unfinishedSessions} non clôturée(s) · {a.cancelledSessions} annulée(s).</p>
   {a.state==="no_sessions"?<p className="text-sm text-amber-800">Aucune séance officielle exploitable à cette date. Les absences et les retards sont indéterminés.</p>:a.state==="partial"?<p className="text-sm text-amber-800">Données partielles ou justificatifs à traiter. Ces valeurs ne sont pas définitives.</p>:<p className="text-sm">Les séances enregistrées sont exploitables ; la couverture de toutes les heures de cours reste à vérifier.</p>}
   <div className="grid grid-cols-1 sm:grid-cols-2 gap-2 text-sm">
    {[
     ["Absences justifiées",a.justifiedAbsences,a.justifiedMinutes],["Absences non justifiées",a.unjustifiedAbsences,a.unjustifiedMinutes],
     ["Absences avec justificatif en attente",a.pendingAbsences,a.pendingMinutes],
     ["Total des absences (séances observées)",a.justifiedAbsences===null||a.unjustifiedAbsences===null||a.pendingAbsences===null?null:a.justifiedAbsences+a.unjustifiedAbsences+a.pendingAbsences,a.justifiedMinutes===null||a.unjustifiedMinutes===null||a.pendingMinutes===null?null:a.justifiedMinutes+a.unjustifiedMinutes+a.pendingMinutes],
     ["Retards",a.late,a.lateMinutes]
    ].map(([label,count,mins])=><div key={String(label)} className="rounded border p-3"><p className="text-xs text-slate-600">{label}</p><p className="font-bold text-xl">{show(count)}</p><p>{duration(typeof mins==="number"?mins:null)}</p></div>)}
   </div>
   {a.overlap&&<p role="alert" className="text-sm text-amber-800">Séances qui se chevauchent : durées non calculées.</p>}
   <p className="text-xs text-slate-600">Séances non exploitables : {a.unusableClosedSessions}. Liens pédagogiques à contrôler : {a.unlinkedSessions}. Justificatifs de retard en attente : {show(a.pendingLateJustifications)}. Les heures d’absence sont les durées des séances enregistrées, pas une certification de couverture trimestrielle.</p>
  </>}
 </section>;
}
