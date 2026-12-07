import {useEffect,useState} from "react";
import {AUTO_REFERENCE} from "../lib/hostedBulletinAutomation";
import {useSuggestionRules} from "../lib/hostedSuggestionRulesApi";
import {appreciationFromRules,distinctionFromRules} from "../lib/hostedSuggestionRulesModel";
import {type DraftScope} from "../lib/pedagogicalBulletinDraftModel";
import {type HostedCouncilRead,type CouncilAction,type CouncilDecision,type Distinction,type Sanction,isCouncilDecision,distinctionLabels,workSanctionLabels,attendanceSanctionLabels,councilLabels,sourceLabels} from "../lib/hostedCouncilModel";
import {readHostedCouncil,actHostedCouncil} from "../lib/hostedCouncilApi";
type Form=Omit<CouncilDecision,"distinction"|"workSanction"|"attendanceSanction">&{distinction:Distinction|"";workSanction:Sanction|"";attendanceSanction:Sanction|""};
const empty=():Form=>({councilDate:"",reference:"",appreciation:"",distinction:"",workSanction:"",attendanceSanction:""});
function dateLabel(s:string){return s.split("-").reverse().join("/");}
export default function HostedCouncilPanel({scope,studentId,teacher,average=null}:{scope:DraftScope;studentId:string;teacher:boolean;average?:number|null}){
 const [data,setData]=useState<HostedCouncilRead|null>(null),[error,setError]=useState(""),[message,setMessage]=useState(""),[busy,setBusy]=useState(false),[refresh,setRefresh]=useState(0);
 const [form,setForm]=useState<Form>(empty),[reason,setReason]=useState("");
 const {schoolId,schoolYearId,classId,periodId}=scope;
 useEffect(()=>{
  let active=true;
  void readHostedCouncil({schoolId,schoolYearId,classId,periodId},studentId)
   .then(r=>{if(active){setData(r);setForm(r.decision??empty());setError("");}})
   .catch(()=>{if(active){setData(null);setError("Relevé du conseil indisponible. Actualisez et vérifiez les habilitations.");}});
  return()=>{active=false;};
 },[schoolId,schoolYearId,classId,periodId,studentId,refresh]);
 const reload=()=>{setData(null);setError("");setRefresh(n=>n+1);};
 const decision={...form,reference:AUTO_REFERENCE,appreciation:form.appreciation.trim()};
 const rules=useSuggestionRules(scope,teacher?studentId:null);
 const suggestedText=data?.sourceState==="ready"?appreciationFromRules(average,rules.policy):null;
 const suggestedDistinction=data?.sourceState==="ready"?distinctionFromRules(average,rules.policy):null;
 const ready=isCouncilDecision(decision);
 const today=new Date().toISOString().slice(0,10);
 const dateValid=form.councilDate!==""&&form.councilDate<=today;
 async function run(action:CouncilAction){
  if(!data||busy)return;
  if(action==="proposed"?(!teacher||!data.canPropose||!ready||!dateValid):teacher||!(action==="confirmed"?data.canConfirm:data.canReturn))return;
  const why=action==="returned"?reason.trim():null;
  if(why!==null&&why.length<5)return;
  const prompt=action==="proposed"?"Confirmer que ce relevé correspond aux décisions consignées du conseil de classe ? Aucun bulletin n’est publié.":action==="confirmed"?"Confirmer le relevé transmis, sans modifier les décisions pédagogiques ?":"Renvoyer le relevé pour correction ? L’historique est conservé.";
  if(!window.confirm(prompt))return;
  setBusy(true);setMessage("");
  try{
   await actHostedCouncil(scope,studentId,data,action,action==="proposed"&&isCouncilDecision(decision)?decision:null,why);
   setReason("");setMessage("Relevé enregistré. Aucun bulletin publié.");reload();
  }catch{setMessage("Action non confirmée : vérifiez la session, les visas et les données. Actualisez avant de réessayer.");reload();}
  finally{setBusy(false);}
 }
 return <section className="rounded-xl border border-slate-200 bg-white p-4 space-y-4">
  <header className="flex flex-wrap items-start justify-between gap-2"><div><p className="text-xs font-bold text-indigo-700">S4-G.6-B2.3 · PILOTE</p><h3 className="font-bold">Conseil de classe — distinctions et sanctions</h3><p className="text-xs text-slate-600">Relevé distinct de l’appréciation générale du professeur principal et du bulletin déjà approuvé.</p></div><button type="button" className="sn-btn-ghost" disabled={busy} onClick={()=>{if(teacher&&data?.canPropose&&JSON.stringify(form)!==JSON.stringify(data.decision??empty())&&!window.confirm("Abandonner la saisie non enregistrée ?"))return;reload();}}>Actualiser le conseil</button></header>
  {error?<p role="alert" className="text-sm text-red-700">{error}</p>:!data?<p role="status" className="text-sm">Vérification des décisions…</p>:<>
   <div className="rounded-lg border bg-slate-50 p-3 text-sm space-y-1"><p className="font-semibold">{councilLabels[data.state]}</p><p className={data.sourceState==="ready"?"text-emerald-700":"text-amber-800"}>{sourceLabels[data.sourceState]}</p></div>
   {teacher&&data.canPropose?<div className="space-y-3">
    <div className="grid gap-3 md:grid-cols-2">
     <label className="block text-sm font-semibold">Date du conseil<input className="sn-input mt-1 w-full" type="date" max={today} value={form.councilDate} disabled={busy} onChange={e=>setForm(f=>({...f,councilDate:e.target.value}))}/></label>
     <div className="text-sm font-semibold">Référence interne du conseil<p className="sn-input mt-1 bg-slate-50 text-sm font-normal">Attribuée automatiquement par classe, période et date</p><p className="text-xs font-normal text-slate-500">Distincte d’un PV officiel signé.</p></div>
    </div>
    <label className="block text-sm font-semibold">Appréciation du conseil de classe<textarea className="sn-input mt-1 w-full" rows={3} maxLength={1000} value={form.appreciation} disabled={busy} onChange={e=>setForm(f=>({...f,appreciation:e.target.value}))}/></label>
    {(!form.appreciation.trim()&&suggestedText||!form.distinction&&suggestedDistinction)&&<div className="rounded border bg-slate-50 p-3 text-sm space-y-2"><p>Suggestions facultatives{rules.version?" · modèle v"+rules.version:""}.</p>{!form.appreciation.trim()&&suggestedText&&<p>{suggestedText}</p>}{!form.distinction&&suggestedDistinction&&<p>{distinctionLabels[suggestedDistinction]}</p>}<button type="button" className="sn-btn-ghost" disabled={busy} onClick={()=>setForm(f=>({...f,appreciation:f.appreciation||suggestedText||"",distinction:f.distinction||suggestedDistinction||""}))}>Insérer dans les champs vides</button></div>}
    <div className="grid gap-3 md:grid-cols-3">
     <label className="block text-sm font-semibold">Distinction<select className="sn-input mt-1 w-full" value={form.distinction} disabled={busy} onChange={e=>setForm(f=>({...f,distinction:e.target.value as Form["distinction"]}))}><option value="">Choisir explicitement</option>{Object.entries(distinctionLabels).map(([k,v])=><option key={k} value={k}>{v}</option>)}</select></label>
     <label className="block text-sm font-semibold">Sanction de travail<select className="sn-input mt-1 w-full" value={form.workSanction} disabled={busy} onChange={e=>setForm(f=>({...f,workSanction:e.target.value as Form["workSanction"]}))}><option value="">Choisir explicitement</option>{Object.entries(workSanctionLabels).map(([k,v])=><option key={k} value={k}>{v}</option>)}</select></label>
     <label className="block text-sm font-semibold">Sanction d’assiduité<select className="sn-input mt-1 w-full" value={form.attendanceSanction} disabled={busy} onChange={e=>setForm(f=>({...f,attendanceSanction:e.target.value as Form["attendanceSanction"]}))}><option value="">Choisir explicitement</option>{Object.entries(attendanceSanctionLabels).map(([k,v])=><option key={k} value={k}>{v}</option>)}</select></label>
    </div>
    <p className="text-xs text-slate-600">Les choix proviennent du conseil, pas d’une attribution automatique selon les notes. Sélectionnez « aucune » si aucune mesure n’a été décidée.</p>
    <button type="button" className="sn-btn-primary" disabled={busy||!ready||!dateValid} onClick={()=>void run("proposed")}>Transmettre le relevé du conseil</button>
   </div>:data.decision?<div className="rounded-lg border p-3 space-y-3">
    <p className="text-sm"><strong>{dateLabel(data.decision.councilDate)}</strong> · {data.decision.reference}</p>
    <div><p className="text-xs font-semibold text-slate-600">Appréciation du conseil</p><p className="text-sm whitespace-pre-wrap break-words">{data.decision.appreciation}</p></div>
    <div className="grid gap-2 md:grid-cols-3">{[["Distinction",distinctionLabels[data.decision.distinction]],["Travail",workSanctionLabels[data.decision.workSanction]],["Assiduité",attendanceSanctionLabels[data.decision.attendanceSanction]]].map(([name,value])=><div key={name} className="rounded-lg bg-slate-50 p-2"><p className="text-xs text-slate-600">{name}</p><p className="text-sm font-semibold">{value}</p></div>)}</div>
   </div>:<p className="text-sm text-slate-600">Aucun relevé de conseil enregistré.</p>}
   {!teacher&&(data.canConfirm||data.canReturn)&&<div className="space-y-2">
    {data.canReturn&&<label className="block text-sm font-semibold">Motif du retour<textarea className="sn-input mt-1 w-full" maxLength={2000} value={reason} disabled={busy} onChange={e=>setReason(e.target.value)}/></label>}
    <div className="flex flex-wrap gap-2">{data.canConfirm&&<button type="button" className="sn-btn-primary" disabled={busy} onClick={()=>void run("confirmed")}>Confirmer le relevé</button>}
    {data.canReturn&&<button type="button" className="sn-btn-ghost" disabled={busy||reason.trim().length<5} onClick={()=>void run("returned")}>Renvoyer pour correction</button>}</div>
   </div>}
   {data.history.length>0&&<details><summary className="cursor-pointer text-sm font-semibold">Historique du conseil ({data.history.length})</summary>{data.history.map(e=><div key={e.eventId} className="mt-2 border-t pt-2 text-sm"><strong>{councilLabels[e.action]}</strong> · {e.actorName}<p className="text-xs text-slate-600">{new Date(e.createdAt).toLocaleString("fr-FR")}</p>{e.reason&&<p className="whitespace-pre-wrap break-words">{e.reason}</p>}</div>)}</details>}
  </>}
  {message&&<p role="status" className="text-sm">{message}</p>}
  <p className="text-xs text-slate-600">Le relevé est lié aux résultats, au classement et aux visas de matière actuels. Il ne constitue ni un procès-verbal officiel signé, ni une autorisation de publication. Le PDF historique reste intact.</p>
 </section>;
}
