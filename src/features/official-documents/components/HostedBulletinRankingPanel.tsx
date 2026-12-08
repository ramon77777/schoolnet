import {useEffect,useState} from "react";
import {type DraftScope,type SubjectSummary,formatDraftScore} from "../lib/pedagogicalBulletinDraftModel";
import {type HostedBulletinRanking,formatBulletinRank} from "../lib/hostedBulletinRankingModel";
import {readHostedRanking} from "../lib/hostedBulletinRankingApi";
export default function HostedBulletinRankingPanel({scope,studentId,subjects}:{scope:DraftScope;studentId:string;subjects:SubjectSummary[]}){
 const [rank,setRank]=useState<HostedBulletinRanking|null>(null),[error,setError]=useState(""),[refresh,setRefresh]=useState(0);
 const {schoolId,schoolYearId,classId,periodId}=scope;
 useEffect(()=>{
  let active=true;
  void readHostedRanking({schoolId,schoolYearId,classId,periodId},studentId,subjects.map(s=>s.subjectId))
   .then(r=>{if(active){setRank(r);setError("");}})
   .catch(()=>{if(active){setRank(null);setError("Classement indisponible. Actualisez le dossier et vérifiez les habilitations.");}});
  return()=>{active=false;};
 },[schoolId,schoolYearId,classId,periodId,studentId,subjects,refresh]);
 return <section className="rounded-xl border border-slate-200 bg-white p-4 space-y-3">
  <header className="flex flex-wrap items-center justify-between gap-2"><div><p className="text-xs font-bold text-indigo-700">S4-G.6-B2.1 · PILOTE</p><h3 className="font-bold">Classement et statistiques de la classe</h3><p className="text-xs text-slate-600">Aperçu calculé sur les résultats actuels, distinct du bulletin déjà approuvé.</p></div><button type="button" className="sn-btn-ghost" onClick={()=>{setRank(null);setError("");setRefresh(n=>n+1);}}>Actualiser le classement</button></header>
  {error?<p role="alert" className="text-sm text-red-700">{error}</p>:!rank?<p role="status" className="text-sm">Calcul du classement…</p>:<>
   <p className="text-sm text-slate-600">Effectif actuel : <strong>{rank.studentCount}</strong>{rank.readyCount!==null&&<> · Résultats complets : <strong>{rank.readyCount}/{rank.studentCount}</strong></>}</p>
   {rank.state==="ready"?<>
    <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
     {[["Rang général",formatBulletinRank(rank.rank,rank.tied)+" / "+rank.studentCount],["Moyenne de classe",formatDraftScore(rank.classAverage)+" / 20"],["Plus forte moyenne",formatDraftScore(rank.classMax)+" / 20"],["Plus faible moyenne",formatDraftScore(rank.classMin)+" / 20"]].map(([label,value])=><div key={label} className="rounded-lg border bg-slate-50 p-3"><p className="text-xs text-slate-600">{label}</p><p className="font-semibold text-lg">{value}</p></div>)}
    </div>
    <div className="overflow-x-auto"><table className="w-full text-sm text-left"><thead><tr><th className="p-2">Matière</th><th className="p-2">Rang par matière</th></tr></thead><tbody>
     {subjects.map(s=>{const item=rank.subjects.find(r=>r.subjectId===s.subjectId);return <tr className="border-t" key={s.subjectId}><th className="p-2">{s.subjectName}</th><td className="p-2">{item?formatBulletinRank(item.rank,item.tied)+" / "+rank.studentCount:"—"}</td></tr>;})}
    </tbody></table></div>
   </>:<p role="alert" className="text-sm text-amber-800">{rank.state==="incomplete"?"Classement indisponible : les résultats attendus de la classe ne sont pas tous complets.":rank.state==="cohort_review"?"Classement indisponible : les inscriptions et transferts doivent être vérifiés.":"Classement indisponible : programme non configuré ou non approuvé."}</p>}
  </>}
  <p className="text-xs text-slate-600">Rangs décroissants sur les moyennes affichées à deux décimales. Ex æquo : 1er, 2e, 2e, 4e. Aucune note des autres élèves n’est renvoyée. Cet aperçu ne modifie pas le PDF historique.</p>
 </section>;
}
