import { useEffect, useState } from "react";
import { allowedAnnualActions, annualCommand, type AnnualAction, type AnnualActor, type AnnualCandidateApi, type AnnualDecision, type AnnualReadiness, type AnnualRow } from "../lib/scopedAnnualDecisions";

const PAGE=25;
const DECISIONS: Record<AnnualDecision,string>={re_enroll:"Passage au niveau suivant",repeat:"Redoublement",leave:"Non-réinscription / départ"};
const STATES: Record<AnnualRow["state"],string>={pending:"Sans décision",stale:"À renouveler",proposed:"Proposée",family_confirmed:"Confirmée par la famille",family_declined:"Refusée / retirée",approved:"Vérifiée"};
const ACTIONS: Record<AnnualAction,string>={propose:"Enregistrer la proposition",approve:"Valider la décision",confirm:"Confirmer la décision",decline:"Refuser la proposition",withdraw:"Retirer ma confirmation",verify:"Vérifier et valider"};

function DecisionCard({row,role,disabled,send}:{row:AnnualRow;role:AnnualActor;disabled:boolean;send:(action:AnnualAction,decision?:AnnualDecision,target?:string,note?:string)=>Promise<void>}) {
  const options=allowedAnnualActions(role,row);
  const [decision,setDecision]=useState<AnnualDecision| "">(row.decision??"");
  const [target,setTarget]=useState(row.target_class_id??"");
  const [note,setNote]=useState("");
  const [ack,setAck]=useState(false);
  return <article className="space-y-3 rounded-xl border bg-card p-4">
    <div className="flex flex-wrap items-start justify-between gap-2"><div>
      <h2 className="font-semibold">{row.student_name??"Apprenant"} </h2>
      <p className="text-sm text-muted-foreground">{row.source_class} · {row.learning_context==="free_group"?"SCHOOLNET Général":row.learning_context==="school"?"Établissement":"Registre historique"}</p>
    </div><span className="rounded-full bg-muted px-3 py-1 text-xs">{STATES[row.state]} · v{row.version}</span></div>
    {row.decision&&<p className="text-sm"><strong>{DECISIONS[row.decision]}</strong>{row.target_class_name?" · "+row.target_class_name:""}</p>}
    {!row.source_valid&&<p role="alert" className="text-sm text-amber-700">Dossier source à rapprocher avant toute décision.</p>}
    {options.includes("propose")&&<div className="space-y-2 rounded-lg border p-3">
      <label className="block text-sm">Décision envisagée<select className="mt-1 w-full rounded-md border bg-background p-2" value={decision} disabled={disabled} onChange={e=>{setDecision(e.target.value as AnnualDecision|"");setTarget("");}}>
        <option value="">Choisir une décision</option>{Object.entries(DECISIONS).map(([id,label])=><option key={id} value={id}>{label}</option>)}</select></label>
      {decision&&decision!=="leave"&&<label className="block text-sm">Classe cible<select value={target} className="mt-1 w-full rounded-md border bg-background p-2" disabled={disabled} onChange={e=>setTarget(e.target.value)}>
        <option value="">Choisir une classe</option>{row.target_options.filter(t=>t.decision===decision).map(t=><option key={t.id} value={t.id}>{t.name}</option>)}</select></label>}
      {row.version>0&&<p className="text-xs text-muted-foreground">Une nouvelle proposition annule les accords précédents.</p>}
      <button type="button" disabled={disabled||!decision||(decision!=="leave"&&!target)} className="rounded-md bg-primary px-3 py-2 text-sm text-primary-foreground disabled:opacity-50" onClick={()=>void send("propose",decision||undefined,target||undefined)}>{ACTIONS.propose}</button>
    </div>}
    {options.includes("verify")&&<label className="block text-sm">Note de vérification familiale<textarea className="mt-1 w-full rounded-md border bg-background p-2" value={note} disabled={disabled} maxLength={1000} onChange={e=>setNote(e.target.value)}/></label>}
    {options.some(a=>a!=="propose")&&<label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={ack} disabled={disabled} onChange={e=>setAck(e.target.checked)}/> Je confirme mon choix pour cette décision.</label>}
    <div className="flex flex-wrap gap-2">{options.filter(a=>a!=="propose").map(a=><button key={a} type="button" disabled={disabled||!ack||(a==="verify"&&note.trim().length<10)} className="rounded-md border px-3 py-2 text-sm disabled:opacity-50" onClick={()=>void send(a,undefined,undefined,a==="verify"?note:undefined)}>{ACTIONS[a]}</button>)}</div>
  </article>;
}

// Candidate only: no live Supabase client, route or feature activation.
// The caller must supply a verified, isolated transport. The server determines scope.
export default function ScopedAnnualDecisionsCandidate({api,role,sourceYear,targetYear,title}:{api:AnnualCandidateApi;role:AnnualActor;sourceYear:string;targetYear:string;title:string}) {
  const [page,setPage]=useState<{api:AnnualCandidateApi;role:AnnualActor;target:string;after:string|null;generation:number;rows:AnnualRow[]}|null>(null);
  const [busy,setBusy]=useState(false);
  const [error,setError]=useState("");
  const [generation,refresh]=useState(0);
  const [summary,setSummary]=useState<AnnualReadiness|null>(null);
  const [after,setAfter]=useState<string|null>(null);
  const loaded=page?.api===api&&page.role===role&&page.target===targetYear&&page.after===after&&page.generation===generation;
  const rows=loaded?page.rows:[];
  useEffect(()=>{
    let live=true;
    void api.list(targetYear,after,PAGE).then(next=>{if(live)setPage({api,role,target:targetYear,after,generation,rows:next});})
      .catch(()=>{if(live){setPage({api,role,target:targetYear,after,generation,rows:[]});setError("Lecture indisponible. Actualisez la page.");}});
    return ()=>{live=false;};
  },[api,role,targetYear,after,generation]);
  async function send(row:AnnualRow,action:AnnualAction,decision?:AnnualDecision,target?:string,note?:string){
    setBusy(true);setError("");setSummary(null);
    try{await api.action(annualCommand(role,row,action,decision,target,note));refresh(x=>x+1);}
    catch(e){setError(e instanceof Error?e.message:"Décision non enregistrée. Actualisez.");refresh(x=>x+1);}
    finally{setBusy(false);}
  }
  async function review(){
    setBusy(true);setError("");setSummary(null);
    try{setSummary(await api.ready(sourceYear,targetYear));}
    catch{setError("Préparation incomplète : vérifiez les décisions, habilitations et capacités.");}
    finally{setBusy(false);}
  }
  return <section className="mx-auto max-w-6xl space-y-4 p-4">
    <div className="flex flex-wrap items-center justify-between gap-3"><div><h1 className="text-2xl font-semibold">Préparation des réinscriptions</h1><p className="text-sm text-muted-foreground">{title} · Candidat de recette isolée</p></div>
      <button type="button" disabled={busy} className="rounded-md border px-3 py-2 text-sm" onClick={()=>{setError("");setAfter(null);setSummary(null);refresh(x=>x+1);}}>Actualiser</button></div>
    <p className="rounded-lg border bg-muted p-3 text-sm">Les décisions sont enregistrées uniquement dans l’environnement de recette. Aucune inscription, affectation ou année scolaire n'est basculée.</p>
    {error&&<p role="alert" className="rounded-md bg-amber-50 p-3 text-sm text-amber-900">{error}</p>}
    {!loaded&&!error&&<p role="status" className="text-sm text-muted-foreground">Chargement du périmètre…</p>}
    {loaded&&rows.length===0&&!error&&<p className="text-sm text-muted-foreground">Aucun dossier disponible dans ce périmètre.</p>}
    {rows.map(row=><DecisionCard key={row.source_enrollment_id+":"+row.version} row={row} role={role} disabled={busy} send={(...args)=>send(row,...args)}/>)}
    <div className="flex gap-2">{after&&<button type="button" disabled={busy} className="rounded-md border p-2 text-sm" onClick={()=>setAfter(null)}>Première page</button>}{rows.length===PAGE&&<button type="button" disabled={busy} className="rounded-md border p-2 text-sm" onClick={()=>setAfter(rows[rows.length-1].source_enrollment_id)}>Page suivante</button>}</div>
    {role==="admin"&&<div className="rounded-xl border p-4"><button type="button" disabled={busy} className="rounded-md border px-3 py-2 text-sm" onClick={()=>void review()}>Contrôler la préparation globale</button>
      {summary&&<p role="status" className="mt-2 text-sm">{summary.source_count} dossiers contrôlés. Préparation vérifiée, sans autorisation de bascule.</p>}</div>}
  </section>;
}
