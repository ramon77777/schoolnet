import {useEffect,useState} from "react";
import {type DraftScope,formatDraftScore} from "../lib/pedagogicalBulletinDraftModel";
import {type HostedSubjectVisas,subjectVisaLabels,subjectSourceLabels} from "../lib/hostedSubjectVisaModel";
import {readHostedSubjectVisas,actHostedSubjectVisa} from "../lib/hostedSubjectVisaApi";

export default function HostedSubjectVisaPanel({scope,studentId,subjectId,disabled=false,savedBody=null}:{scope:DraftScope;studentId:string;subjectId:string|null;disabled?:boolean;savedBody?:string|null}){
 const [data,setData]=useState<HostedSubjectVisas|null>(null),[error,setError]=useState(""),[message,setMessage]=useState(""),[busy,setBusy]=useState(false),[refresh,setRefresh]=useState(0);
 const {schoolId,schoolYearId,classId,periodId}=scope;
 useEffect(()=>{
  let active=true;
  void readHostedSubjectVisas({schoolId,schoolYearId,classId,periodId},studentId,subjectId)
   .then(r=>{if(active){setData(r);setError("");}})
   .catch(()=>{if(active){setData(null);setError("Registre des visas indisponible. Actualisez et vérifiez les habilitations.");}});
  return()=>{active=false;};
 },[schoolId,schoolYearId,classId,periodId,studentId,subjectId,refresh,savedBody]);
 const reload=()=>{setData(null);setError("");setRefresh(n=>n+1);};
 const own=subjectId!==null;
 const row=own?data?.subjects[0]:null;
 const matchesSaved=Boolean(row&&row.appreciation===savedBody&&savedBody!==null);
 async function run(action:"signed"|"revoked"){
  if(!subjectId||!row||disabled||busy||!matchesSaved||(action==="signed"?!row.canSign:!row.canRevoke))return;
  if(!window.confirm(action==="signed"?"Je confirme la moyenne, le coefficient et l’appréciation enregistrés pour cette matière et cet élève. Enregistrer mon visa de contrôle ?":"Retirer mon visa de cette matière ? L’historique sera conservé."))return;
  setBusy(true);setMessage("");
  try{
   await actHostedSubjectVisa(scope,studentId,subjectId,row,action);
   setMessage(action==="signed"?"Visa pédagogique enregistré.":"Visa retiré.");
   reload();
  }catch{setMessage("Action non confirmée : les données ou la session ont pu changer. Actualisez avant de réessayer.");reload();}
  finally{setBusy(false);}
 }
 return <section className="rounded-xl border border-slate-200 bg-white p-4 space-y-3">
  <header className="flex flex-wrap items-start justify-between gap-2"><div><p className="text-xs font-bold text-indigo-700">S4-G.6-B2.2 · PILOTE</p><h3 className="font-bold">{own?"Mon visa par matière":"Identification et visas des enseignants"}</h3><p className="text-xs text-slate-600">Contrôle pédagogique individuel — distinct de l’approbation du bulletin.</p></div><button type="button" className="sn-btn-ghost" disabled={busy||disabled} onClick={reload}>Actualiser les visas</button></header>
  {error?<p role="alert" className="text-sm text-red-700">{error}</p>:!data?<p role="status" className="text-sm">Vérification des visas…</p>:own&&row?<>
   <div className="rounded-lg border p-3 space-y-2">
    <p className="font-semibold">{row.subjectName} · {row.teachers.join(" / ")||"Non renseigné"}</p>
    <p className="text-sm">Moyenne : <strong>{formatDraftScore(row.averageOn20)} / 20</strong> · Coeff. : {row.coefficient??"—"}</p>
    <p className="text-sm whitespace-pre-wrap break-words">Appréciation enregistrée : {row.appreciation??"—"}</p>
    <p className={"text-sm font-semibold "+(row.visaState==="valid"?"text-emerald-700":"text-amber-800")}>{subjectVisaLabels[row.visaState]}{row.visaAt?" · "+new Date(row.visaAt).toLocaleString("fr-FR"):""}</p>
    {row.state!=="ready"&&<p className="text-xs text-amber-800">{subjectSourceLabels[row.state]}</p>}
   </div>
   {(!matchesSaved||disabled)&&<p className="text-xs text-slate-600">Enregistrez ou actualisez votre appréciation avant de viser.</p>}
   <div className="flex flex-wrap gap-2">
    {row.canSign&&<button type="button" className="sn-btn-primary" disabled={busy||disabled||!matchesSaved} onClick={()=>void run("signed")}>Enregistrer mon visa</button>}
    {row.canRevoke&&<button type="button" className="sn-btn-ghost" disabled={busy||disabled||!matchesSaved} onClick={()=>void run("revoked")}>Retirer mon visa</button>}
   </div>
  </>:<div className="overflow-x-auto"><table className="w-full min-w-[460px] text-left text-sm"><thead className="bg-slate-50"><tr><th className="p-2">Matière</th><th className="p-2">Enseignant</th><th className="p-2">Visa / signature</th></tr></thead><tbody>{data.subjects.map(s=><tr className="border-t" key={s.subjectId}><th className="p-2">{s.subjectName}</th><td className="p-2">{s.teachers.join(" / ")||"Non renseigné"}</td><td className="p-2"><p className={s.visaState==="valid"?"text-emerald-700 font-semibold":"text-amber-800"}>{subjectVisaLabels[s.visaState]}</p>{s.visaAt&&<p className="text-xs">{new Date(s.visaAt).toLocaleString("fr-FR")}</p>}{s.state!=="ready"&&<p className="text-xs">{subjectSourceLabels[s.state]}</p>}</td></tr>)}</tbody></table><p className="mt-2 text-xs text-slate-600">{data.subjects.filter(s=>s.visaState==="valid").length}/{data.subjects.length} matières visées. Consultation uniquement.</p></div>}
  {message&&<p role="status" className="text-sm">{message}</p>}
  <p className="text-xs text-slate-600">Le nom provient de l’affectation. Le visa est un acte explicite, pas une signature manuscrite ou électronique qualifiée. Une modification des sources rend le visa de la matière obsolète. Le bulletin historique reste inchangé.</p>
 </section>;
}
