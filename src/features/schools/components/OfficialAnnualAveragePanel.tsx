import {useEffect,useState} from "react";
import {readAnnualPreview} from "../lib/schoolOfficialAnnualAverageApi";
import {formatAnnualScore,type AnnualScope,type AnnualPreview} from "../lib/schoolOfficialAnnualAverageModel";

const periodLabels={missing:"Période à créer",not_configured:"Programme à configurer ou approuver",preview:"Moyennes consultables"};
const studentLabels={ready:"Calculable",incomplete:"À compléter",transfer_review:"Transfert à vérifier"};

export default function OfficialAnnualAveragePanel(scope:AnnualScope){
 const [opened,setOpened]=useState(false);
 const [revision,setRevision]=useState(0);
 return <section className="sn-card space-y-4 p-5 md:p-6">
  <div className="flex flex-wrap items-start justify-between gap-3">
   <div>
    <p className="text-xs font-bold uppercase tracking-widest text-indigo-700">S4-G.3 · Aperçu annuel</p>
    <h2 className="mt-1 text-lg font-bold text-slate-950">Moyennes générales annuelles</h2>
    <p className="mt-1 text-sm text-slate-600">Secondaire général à trois trimestres · (T1 + 2 × T2 + 2 × T3) / 5.</p>
   </div>
   <div className="flex flex-wrap gap-2">
    {opened&&<button type="button" className="sn-btn-ghost" onClick={()=>setRevision(n=>n+1)}>Actualiser l'aperçu annuel</button>}
    <button type="button" className="sn-btn-primary" aria-expanded={opened} onClick={()=>setOpened(v=>!v)}>{opened?"Masquer l'aperçu annuel":"Voir l'aperçu annuel"}</button>
   </div>
  </div>
  <p className="text-xs text-slate-600">Prévisualisation privée calculée à partir des moyennes trimestrielles arrondies à deux décimales. Aucun résultat annuel ne sera publié ici. La formule n'est pas appliquée aux autres régimes scolaires.</p>
  {opened&&<AnnualContent key={revision} {...scope}/>}
 </section>;
}

function AnnualContent({schoolId,schoolYearId,classId}:AnnualScope){
 const [data,setData]=useState<AnnualPreview|null>(null);
 const [status,setStatus]=useState<"loading"|"ready"|"error"|"pending">("loading");
 const [query,setQuery]=useState("");
 const [page,setPage]=useState(1);
 useEffect(()=>{
  let cancelled=false;
  void readAnnualPreview({schoolId,schoolYearId,classId}).then(result=>{
   if(cancelled)return;
   setData(result);setStatus("ready");
  }).catch((cause:unknown)=>{
   if(cancelled)return;
   const e=cause as {code?:string};
   setStatus(e?.code==="PGRST202"||e?.code==="42883"?"pending":"error");
  });
  return()=>{cancelled=true;};
 },[schoolId,schoolYearId,classId]);
 if(status==="loading")return <p role="status" className="text-sm text-slate-600">Calcul de l'aperçu annuel…</p>;
 if(status==="pending")return <p role="status" className="text-sm text-slate-600">Fonction annuelle non installée sur cette base.</p>;
 if(status==="error"||!data)return <p role="alert" className="text-sm text-red-700">Aperçu annuel indisponible ou accès refusé.</p>;
 if(data.state!=="preview")return <p role="status" className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900">{data.state==="unsupported_level"?"Ce niveau ne relève pas du périmètre de cette prévisualisation.":"Le calendrier ne correspond pas au régime trimestriel T1/T2/T3. Aucune moyenne annuelle calculée."}</p>;
 const normalized=query.trim().normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase();
 const filtered=data.students.filter(s=>s.studentName.normalize("NFD").replace(/[\u0300-\u036f]/g,"").toLowerCase().includes(normalized));
 const totalPages=Math.max(1,Math.ceil(filtered.length/20));
 const currentPage=Math.min(page,totalPages);
 const ready=data.students.filter(s=>s.state==="ready").length;
 return <div className="space-y-4">
  <div className="grid gap-3 sm:grid-cols-3">
   {data.periods.map(p=><article key={p.code} className="space-y-1 rounded-xl border border-slate-200 bg-slate-50 p-4">
    <div className="flex items-center justify-between gap-2"><strong>{p.code}</strong><span className="text-xs font-semibold text-indigo-700">Coef. {p.weight}</span></div>
    <p className="text-sm text-slate-700">{periodLabels[p.state]}</p>
    {p.locked!==null&&<p className="text-xs text-slate-500">{p.locked?"Période verrouillée":"Période encore modifiable"}</p>}
   </article>)}
  </div>
  <p role="status" className="rounded-lg bg-blue-50 p-3 text-sm text-slate-700">{ready} / {data.students.length} élève(s) avec moyenne annuelle calculable. Les périodes manquantes ou les résultats incomplets ne sont jamais remplacés par zéro.</p>
  <label className="block space-y-1 text-sm font-semibold"><span>Rechercher un élève</span>
   <input type="search" className="sn-input w-full" value={query} onChange={e=>{setQuery(e.target.value);setPage(1);}} placeholder="Nom de l'élève…" autoComplete="off"/></label>
  <div className="overflow-x-auto rounded-xl border border-slate-200">
   <table className="min-w-[650px] w-full text-left text-sm">
    <thead className="bg-slate-50 text-xs text-slate-600"><tr>
     <th className="p-3">Élève</th><th className="p-3 text-right">T1 (×1)</th><th className="p-3 text-right">T2 (×2)</th><th className="p-3 text-right">T3 (×2)</th><th className="p-3 text-right">MGA / 20</th><th className="p-3">État</th>
    </tr></thead>
    <tbody>{filtered.slice((currentPage-1)*20,currentPage*20).map(s=><tr key={s.studentId} className="border-t border-slate-100">
     <th scope="row" className="p-3 font-medium">{s.studentName}</th>
     {[s.t1,s.t2,s.t3,s.averageOn20].map((n,i)=><td key={i} className={"p-3 text-right tabular-nums "+(i===3?"font-bold":"")}>{formatAnnualScore(n)}</td>)}
     <td className="p-3 text-xs">{studentLabels[s.state]}</td>
    </tr>)}</tbody>
   </table>
  </div>
  {filtered.length===0&&<p className="text-sm text-slate-600">Aucun élève dans ce périmètre.</p>}
  <div className="flex flex-wrap items-center justify-between gap-3 text-sm text-slate-600">
   <span>Page {currentPage} / {totalPages} · {filtered.length} élève(s)</span>
   <div className="flex gap-2">
    <button className="sn-btn-ghost" type="button" disabled={currentPage<=1} onClick={()=>setPage(currentPage-1)}>Précédent</button>
    <button className="sn-btn-ghost" type="button" disabled={currentPage>=totalPages} onClick={()=>setPage(currentPage+1)}>Suivant</button>
   </div>
  </div>
  <p className="text-xs text-slate-500">Aperçu fondé sur les affectations actuelles et les résultats disponibles. Les transferts détectés nécessitent une vérification. Ce calcul ne constitue pas un bulletin annuel figé ou homologué.</p>
 </div>;
}
