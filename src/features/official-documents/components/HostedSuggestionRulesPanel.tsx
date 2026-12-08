import {useEffect,useState} from "react";
import {type DraftScope} from "../lib/pedagogicalBulletinDraftModel";
import {defaultSuggestionRules,isSuggestionRules,appreciationFromRules,distinctionFromRules,type SuggestionRuleRead,type SuggestionRules} from "../lib/hostedSuggestionRulesModel";
import {readSuggestionRules,saveSuggestionRules} from "../lib/hostedSuggestionRulesApi";
import {distinctionLabels} from "../lib/hostedCouncilModel";
export default function HostedSuggestionRulesPanel({scope,studentId,onBusy}:{scope:DraftScope;studentId:string;onBusy:(busy:boolean)=>void}){
 const [current,setCurrent]=useState<SuggestionRuleRead|null>(null),[draft,setDraft]=useState<SuggestionRules>(defaultSuggestionRules),[revision,setRevision]=useState(0),[busy,setBusy]=useState(false),[error,setError]=useState(""),[message,setMessage]=useState(""),[score,setScore]=useState(14);
 const {schoolId,schoolYearId,classId,periodId}=scope;
 useEffect(()=>{
  let active=true;
  void readSuggestionRules({schoolId,schoolYearId,classId,periodId},studentId).then(r=>{if(active){setCurrent(r);setDraft(r.policy??defaultSuggestionRules());setError("");}}).catch(()=>{if(active){setCurrent(null);setError("Paramètres indisponibles. Vérifiez l’installation et vos habilitations.");}});
  return()=>{active=false;};
 },[schoolId,schoolYearId,classId,periodId,studentId,revision]);
 const valid=isSuggestionRules(draft),changed=!!current&&(current.version===0||JSON.stringify(current.policy)!==JSON.stringify(draft));
 const editable=!!current?.canEdit&&!busy;
 const updateBand=(i:number,patch:Partial<SuggestionRules["bands"][number]>)=>setDraft(old=>({...old,bands:old.bands.map((b,j)=>i===j?{...b,...patch}:b)}));
 const distinction=distinctionFromRules(score,draft);
 function reload(){if(changed&&current?.version!==0&&!window.confirm("Abandonner les modifications non enregistrées ?"))return;setCurrent(null);setError("");setMessage("");setRevision(n=>n+1);}
 async function save(){
  if(!current||!editable||!valid||!changed||!window.confirm("Enregistrer une nouvelle version des modèles de suggestion pour cette classe et cette période ? Aucun bulletin ni décision existante ne sera modifié."))return;
  setBusy(true);onBusy(true);setError("");setMessage("");
  try{const next=await saveSuggestionRules(scope,studentId,current,draft);setCurrent(next);setDraft(next.policy!);setMessage("Version "+next.version+" enregistrée. Les suggestions restent facultatives.");}
  catch{setCurrent(null);setError("Enregistrement non confirmé. Rechargez les paramètres avant toute nouvelle tentative.");}
  finally{setBusy(false);onBusy(false);}
 }
 return <section className="rounded-xl border bg-white p-4 space-y-4"><header className="flex flex-wrap justify-between gap-2"><div><h3 className="font-bold">Modèles et critères de suggestion</h3><p className="text-xs text-slate-600">Périmètre pilote : établissement, année, classe et période. Aucune règle réglementaire n’est présumée.</p></div><button type="button" className="sn-btn-ghost" disabled={busy} onClick={reload}>Actualiser</button></header>
 {error?<p role="alert" className="text-red-700 text-sm">{error}</p>:!current?<p role="status">Chargement des paramètres…</p>:<>
  <p className="text-sm font-semibold">{current.version===0?"Modèles proposés — non enregistrés":"Version enregistrée "+current.version}</p>
  <div className="overflow-x-auto"><table className="min-w-[450px] w-full text-sm text-left"><thead className="bg-slate-50"><tr><th className="p-2">À partir de /20</th><th className="p-2">Appréciation suggérée</th></tr></thead><tbody>{draft.bands.map((b,i)=><tr key={i} className="border-t"><td className="p-2"><input aria-label={"Seuil "+(i+1)} type="number" min={0} max={20} step={0.01} className="sn-input w-24" disabled={!editable||i===0} value={Number.isFinite(b.min)?b.min:""} onChange={e=>updateBand(i,{min:e.target.valueAsNumber})}/></td><td className="p-2"><textarea aria-label={"Modèle "+(i+1)} rows={2} maxLength={300} className="sn-input w-full" value={b.text} disabled={!editable} onChange={e=>updateBand(i,{text:e.target.value})}/></td></tr>)}</tbody></table></div>
  <label className="flex gap-2 text-sm font-semibold"><input type="checkbox" checked={draft.distinctions.enabled} disabled={!editable} onChange={e=>setDraft(old=>({...old,distinctions:{...old.distinctions,enabled:e.target.checked}}))}/>Activer les suggestions de distinction</label>
  <div className="grid sm:grid-cols-3 gap-2">{([{key:"honorRoll",label:"Tableau d’honneur"},{key:"encouragement",label:"Encouragements"},{key:"congratulations",label:"Félicitations"}] as const).map(x=><label key={x.key} className="text-sm">{x.label}<input type="number" min={0.01} max={20} step={0.01} className="sn-input w-full" value={Number.isFinite(draft.distinctions[x.key])?draft.distinctions[x.key]:""} disabled={!editable||!draft.distinctions.enabled} onChange={e=>setDraft(old=>({...old,distinctions:{...old.distinctions,[x.key]:e.target.valueAsNumber}}))}/></label>)}</div>
  <div className="rounded-lg border bg-slate-50 p-3 space-y-2"><label className="text-sm">Simulation sur {format(score)} / 20<input type="range" min={0} max={20} step={0.25} value={score} className="w-full" onChange={e=>setScore(Number(e.target.value))}/></label><p>{appreciationFromRules(score,draft)??"Modèle invalide"}</p><p className="text-sm">{distinction?"Suggestion : "+distinctionLabels[distinction]:"Aucune suggestion de distinction"}</p></div>
  {!valid&&<p role="alert" className="text-red-700 text-sm">Les seuils doivent être croissants, compris entre 0 et 20, et chaque modèle doit être renseigné.</p>}
  <div className="flex flex-wrap gap-2"><button type="button" className="sn-btn-ghost" disabled={!editable} onClick={()=>{if(window.confirm("Restaurer les modèles proposés dans le formulaire, sans enregistrer ?"))setDraft(defaultSuggestionRules());}}>Modèles proposés</button><button type="button" className="sn-btn-primary" disabled={!editable||!valid||!changed} onClick={()=>void save()}>Enregistrer les paramètres</button></div>
  <p className="text-xs text-slate-600">Les suggestions ne sont ni des décisions du conseil ni des sanctions. Aucun visa, aucune note et aucun bulletin ne sont modifiés par ce paramétrage.</p>
 </>}
 {message&&<p role="status" className="text-sm text-emerald-700">{message}</p>}
 </section>;
}
function format(n:number){return n.toFixed(2).replace(".",",");}
