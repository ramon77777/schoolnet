import { useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import type { Choice, Register } from "../lib/schoolYearRecovery";
import { prepareScopedAnnualRollover } from "../lib/scopedAnnualRollover";
import { readAnnualSchoolLabels, type AnnualSchoolLabel } from "../lib/scopedAnnualRolloverApi";

const empty: Choice = {decision:"pending",classId:""};

export default function ScopedAnnualRolloverPanel({ register, refresh, back }: {
  register: Register; refresh:()=>void; back?:()=>void;
}) {
  const [choices,setChoices]=useState<Map<string,Choice>>(()=>new Map());
  const [scopeFilter,setScopeFilter]=useState("");
  const [schools,setSchools]=useState<AnnualSchoolLabel[]>([]);
  useEffect(()=>{let live=true;void readAnnualSchoolLabels().then(rows=>{if(live)setSchools(rows);}).catch(()=>{});return()=>{live=false;};},[]);
  const plan=useMemo(()=>prepareScopedAnnualRollover(register,choices),[register,choices]);
  const label=(scope:string)=>{
    if(scope==="legacy")return "Registre historique";
    if(scope==="free_group")return "SCHOOLNET Général";
    const school=schools.find(s=>s.id===scope.slice(7));
    return school ? school.name+(school.status==="active"?"":" (à vérifier)") : "Établissement · "+scope.slice(7,15);
  };
  function change(id:string,value:Choice){
    setChoices(previous=>new Map(previous).set(id,value));
  }
  return <div className="mx-auto max-w-6xl space-y-5 p-4 sm:p-6">
    <div className="flex flex-wrap items-center justify-between gap-3">
      <div><h1 className="text-2xl font-semibold">Préparer l'année suivante</h1>
      <p className="text-sm text-muted-foreground">Planification par périmètre · simulation non enregistrée</p></div>
      <div className="flex gap-2">
        {back?<button type="button" className="rounded-md border px-3 py-2 text-sm" onClick={back}>Retour au registre</button>:<Link to="/app/admin/enrollments" className="rounded-md border px-3 py-2 text-sm">Inscriptions</Link>}
        <button type="button" className="rounded-md border px-3 py-2 text-sm" onClick={refresh}>Actualiser</button>
      </div>
    </div>
    <section className="rounded-xl border bg-card p-4">
      <div className="text-xs font-medium text-muted-foreground">Calendrier partagé</div>
      <div className="mt-1 text-xl font-semibold">{plan.source?.name??"Non disponible"} → {plan.target?.name??"À préparer"}</div>
      <p className="mt-2 text-sm">Chaque décision reste dans son établissement ou son groupe libre. Aucun compte, dossier, paiement, bulletin ou calendrier n'est modifié.</p>
      {plan.blockers.length>0&&<ul role="alert" className="mt-3 list-disc space-y-1 rounded-md bg-amber-50 p-3 pl-7 text-sm text-amber-950">{plan.blockers.map(message=><li key={message}>{message}</li>)}</ul>}
    </section>
    <div className="grid gap-3 sm:grid-cols-3">
      {plan.scopes.map(s=><button type="button" key={s.id} onClick={()=>setScopeFilter(old=>old===s.id?"":s.id)}
        aria-pressed={scopeFilter===s.id} className={"rounded-xl border p-4 text-left "+(scopeFilter===s.id?"ring-2 ring-primary":"bg-card")}>
        <div className="text-sm font-medium">{label(s.id)}</div>
        <div className="mt-1 text-2xl font-semibold">{s.ready}/{s.count}</div>
        <div className="text-xs text-muted-foreground">propositions cohérentes</div>
      </button>)}
    </div>
    <section className="space-y-3">
      {plan.lines.filter(l=>!scopeFilter||l.scope===scopeFilter).map(line=>{
        const selected=choices.get(line.row.enrollment_id)??empty;
        return <article key={line.row.enrollment_id} className="rounded-xl border bg-card p-4">
          <div className="flex flex-wrap justify-between gap-2"><div><h2 className="font-medium">{line.row.student_name??"Apprenant"}</h2><div className="text-sm text-muted-foreground">{line.sourceClass.name} · {label(line.scope)}</div></div>
          <span className={"rounded-full px-3 py-1 text-xs "+(line.state==="ready"?"bg-emerald-100 text-emerald-800":"bg-muted")}>{line.state==="ready"?"Proposition cohérente":"À vérifier"}</span></div>
          <div className="mt-3 grid gap-3 sm:grid-cols-2">
            <label className="text-sm">Décision envisagée<select className="mt-1 w-full rounded-md border bg-background p-2" value={selected.decision}
              onChange={event=>change(line.row.enrollment_id,{decision:event.target.value as Choice["decision"],classId:""})}>
              <option value="pending">En attente</option><option value="re_enroll">Passage au niveau suivant</option><option value="repeat">Redoublement</option><option value="leave">Départ / non-réinscription</option></select></label>
            {(selected.decision==="re_enroll"||selected.decision==="repeat")&&<label className="text-sm">Classe cible<select className="mt-1 w-full rounded-md border bg-background p-2" value={selected.classId}
              onChange={event=>change(line.row.enrollment_id,{...selected,classId:event.target.value})}><option value="">Choisir</option>{line.options.map(c=><option key={c.id} value={c.id}>{c.name}{c.max_students!=null?" · "+c.max_students+" places":""}</option>)}</select></label>}
          </div>
          <p className="mt-2 text-sm text-muted-foreground">{line.message}</p>
        </article>;
      })}
    </section>
    <div aria-live="polite" className="rounded-xl border p-4">
      <strong>{plan.complete?"Plan structurel complet":"Plan incomplet ou à rapprocher"}</strong>
      <p className="mt-1 text-sm">Les affiliations, affectations officielles et autorisations de réinscription devront être contrôlées par le serveur. Aucune bascule réelle n'est disponible ici.</p>
    </div>
  </div>;
}
