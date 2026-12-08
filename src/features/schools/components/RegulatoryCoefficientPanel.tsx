import {useEffect,useState} from "react";
import {getRegulatoryComparison,type RegulatoryComparison,type RegulatoryStatus} from "../lib/regulatoryCoefficientApi";

type Props={schoolId:string;periodId:string;yearId:string;classId?:string;subjectId?:string};
const labels:Record<RegulatoryStatus,string>={
 local_subject:"Matière locale — règle distincte requise",
 unbound:"Aucun profil réglementaire associé",
 missing_rule:"Règle absente du référentiel associé",
 not_configured:"Coefficient local non configuré",
 match:"Concordant",
 different:"Écart à examiner",
};
export default function RegulatoryCoefficientPanel(props:Props){
 const [revision,setRevision]=useState(0);
 return <Comparison key={[props.schoolId,props.periodId,props.yearId,props.classId,props.subjectId,revision].join("|")}
  {...props} refresh={()=>setRevision(n=>n+1)}/>;
}
function Comparison({schoolId,periodId,yearId,classId,subjectId,refresh}:Props&{refresh:()=>void}){
 const [data,setData]=useState<RegulatoryComparison|null>(null);
 const [state,setState]=useState<"loading"|"ready"|"pending"|"error">("loading");
 useEffect(()=>{
  let cancelled=false;
  void getRegulatoryComparison(schoolId,periodId,yearId).then(result=>{
   if(cancelled)return;
   setData(result);setState("ready");
  }).catch((cause:unknown)=>{
   if(cancelled)return;
   const e=cause as {code?:string};
   setState(e?.code==="PGRST202"||e?.code==="42883"?"pending":"error");
  });
  return()=>{cancelled=true;};
 },[schoolId,periodId,yearId]);
 const rows=(data?.rows??[]).filter(r=>(!classId||r.classId===classId)&&(!subjectId||r.subjectId===subjectId));
 return <section className="space-y-3 rounded-xl border border-indigo-100 bg-indigo-50/40 p-4">
  <div className="flex flex-wrap items-start justify-between gap-2">
   <div>
    <p className="text-xs font-bold uppercase tracking-widest text-indigo-700">S4-G.2-B · Référentiel centralisé</p>
    <h3 className="mt-1 font-bold text-slate-950">Coefficients réglementaires des matières</h3>
    <p className="mt-1 text-sm text-slate-600">Comparaison en lecture seule, selon l'année scolaire, le niveau, la série et le programme explicitement associés à la classe et à la période.</p>
   </div>
   <button type="button" className="sn-btn-ghost" onClick={refresh}>Actualiser</button>
  </div>
  <p className="text-xs text-slate-600">Aucun coefficient n'est appliqué automatiquement à ce stade. Les paramètres enregistrés restent utilisés par le moteur actuel et ne sont pas homologués par cet écran.</p>
  {state==="loading"&&<p role="status" className="text-sm">Chargement du référentiel…</p>}
  {state==="pending"&&<p role="status" className="text-sm text-slate-600">Référentiel non activé sur cette base.</p>}
  {state==="error"&&<p role="alert" className="text-sm text-red-700">Comparaison indisponible ou accès refusé. Aucune valeur réglementaire estimée.</p>}
  {state==="ready"&&<>
   {rows.length===0?<p role="status" className="text-sm text-slate-600">Aucune matière autorisée dans ce périmètre.</p>:<>
    {rows.some(r=>r.status==="unbound")&&<p role="status" className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900">Un profil réglementaire vérifié doit être associé à la classe et à la période. Aucun coefficient national n'est supposé.</p>}
    <div className="overflow-x-auto rounded-lg border border-slate-200 bg-white">
     <table className="w-full min-w-[540px] text-left text-sm">
      <thead className="bg-slate-50 text-xs text-slate-600">
       <tr><th className="p-3">Classe · matière</th><th className="p-3">Enregistré</th><th className="p-3">Référentiel</th><th className="p-3">État et source</th></tr>
      </thead>
      <tbody>{rows.map(r=><tr className="border-t border-slate-200" key={r.classId+"|"+r.subjectId}>
       <th scope="row" className="p-3 font-medium">{r.className} · {r.subjectName}</th>
       <td className="p-3">{r.savedCoefficient??"Non défini"}</td>
       <td className="p-3">{r.referenceCoefficient??"—"}</td>
       <td className="p-3">
        <span className={r.status==="match"?"font-semibold text-emerald-800":"font-medium text-slate-700"}>{labels[r.status]}</span>
        {r.reference&&<p className="mt-1 text-xs text-slate-500">{r.reference.source} · v{r.reference.version} · {r.reference.programme} / {r.reference.cycle} / {r.reference.series} / {r.reference.variant}{r.reference.locator?" · "+r.reference.locator:""}</p>}
       </td>
      </tr>)}</tbody>
     </table>
    </div>
   </>}
  </>}
 </section>;
}
