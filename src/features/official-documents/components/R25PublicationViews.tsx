import {modeName,formatR25Date,type R25Config,type R25Mode,type R25HistoryRow,type R25Document} from "../lib/r25PublicationUiModel";
const modes=[{id:"simplified",title:"Mode simplifié",subtitle:"Un administrateur habilité",description:"Un seul administrateur assure l’autorisation, la demande et la finalisation après approbation et visa.",steps:["Bulletin approuvé et visé","Publication en une action","Mise à disposition des familles autorisées"]},{id:"advanced",title:"Mode avancé",subtitle:"Trois responsables distincts",description:"Séparation des responsabilités pour les établissements souhaitant un circuit de validation renforcé.",steps:["Responsable Autorisations","Responsable Publication","Approbateur : contrôle final"]}] as const;
export function R25Header({title,description}:{title:string;description:string}){
 return <header className="rounded-2xl border border-indigo-200 bg-gradient-to-br from-indigo-950 via-indigo-900 to-blue-700 p-5 text-white shadow-sm md:p-8">
  <div className="flex flex-wrap items-start justify-between gap-3"><p className="text-xs font-bold uppercase tracking-widest text-indigo-200">SCHOOLNET · Gestion des bulletins</p><span className="rounded-full bg-amber-100 px-3 py-1.5 text-xs font-semibold text-amber-950">Spécimen de test · Non officiel</span></div>
  <h1 className="mt-3 text-2xl font-extrabold md:text-3xl">{title}</h1><p className="mt-3 max-w-3xl text-sm leading-6 text-indigo-100">{description}</p>
 </header>;
}
export function R25ModeCards({config,selected,editable,disabled,onSelect}:{config:R25Config;selected:R25Mode|null;editable:boolean;disabled:boolean;onSelect:(mode:R25Mode)=>void}){
 const canEdit=editable&&config.canConfigure;
 return <section className="sn-card space-y-4 p-5 md:p-6" aria-label="Mode de publication">
  <div className="flex flex-wrap items-center justify-between gap-3"><h2 className="text-lg font-extrabold text-slate-900">Mode de publication</h2><span className={config.configured?"rounded-full bg-emerald-100 px-3 py-1.5 text-sm font-semibold text-emerald-900":"rounded-full bg-slate-100 px-3 py-1.5 text-sm font-semibold text-slate-700"}>{modeName(config.mode)}{config.configured?" · V"+config.version:""}</span></div>
  {!config.configured&&<p className="rounded-xl border border-amber-200 bg-amber-50 p-3 text-sm text-amber-950">Aucun mode n’a été configuré. Le nouveau circuit reste indisponible jusqu’à une décision explicite du Super Administrateur.</p>}
  {!canEdit&&<p className="text-sm text-slate-600">Consultation uniquement. Le choix du mode relève du Super Administrateur SCHOOLNET.</p>}
  <fieldset disabled={disabled||!canEdit} className="grid min-w-0 gap-4 lg:grid-cols-2"><legend className="sr-only">Choisir le mode de publication</legend>
   {modes.map(m=><label key={m.id} className={"block min-w-0 rounded-2xl border p-4 md:p-5 "+(selected===m.id?"border-indigo-500 bg-indigo-50/50 ring-1 ring-indigo-400":"border-slate-200 bg-white")+(canEdit&&!disabled?" cursor-pointer":"")}>
    <div className="flex items-start justify-between gap-3"><div><p className="text-xs font-semibold uppercase tracking-wide text-indigo-700">{m.subtitle}</p><h3 className="mt-2 text-lg font-extrabold text-slate-950">{m.title}</h3></div>{canEdit&&<input type="radio" name="r25-mode" value={m.id} checked={selected===m.id} onChange={()=>onSelect(m.id)} className="mt-1 size-5 accent-indigo-700"/>}</div>
    <p className="mt-3 text-sm leading-6 text-slate-600">{m.description}</p>
    <ol className="mt-4 space-y-3 border-t border-slate-200 pt-4">{m.steps.map((step,i)=><li key={step} className="flex items-start gap-3 text-sm text-slate-800"><span className="flex size-6 shrink-0 items-center justify-center rounded-full bg-white font-bold text-indigo-800 ring-1 ring-indigo-200">{i+1}</span><span>{step}</span></li>)}</ol>
    {config.mode===m.id&&<p className="mt-4 text-xs font-semibold text-emerald-800">Mode actuellement enregistré</p>}
   </label>)}
  </fieldset>
  <div className="rounded-xl bg-slate-50 p-4 text-sm leading-6 text-slate-700"><strong>Contrôles identiques dans les deux modes.</strong> Les notes, moyennes, visas, données pédagogiques, règles familiales et historiques restent protégés. Un changement de mode ne modifie aucun bulletin historique.</div>
 </section>;
}
export function R25History({rows,version}:{rows:R25HistoryRow[];version:number}){
 return <section className="sn-card p-5 md:p-6" aria-label="Historique des décisions"><div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-lg font-extrabold text-slate-900">Historique des décisions</h2><span className="text-sm text-slate-500">{rows.length} sur {version}</span></div>
 {rows.length===0?<p className="mt-4 text-sm text-slate-600">Aucune décision enregistrée.</p>:<div className="mt-4 divide-y divide-slate-100">{rows.map(row=><article key={row.configurationId} className="py-4"><div className="flex flex-wrap items-center justify-between gap-2"><p className="font-semibold text-slate-900">Version {row.version} · {modeName(row.mode)}</p><time dateTime={row.createdAt} className="text-sm text-slate-500">{formatR25Date(row.createdAt)} (Abidjan)</time></div><p className="mt-2 break-words text-sm leading-6 text-slate-700">{row.reason}</p><p className="mt-1 text-xs text-slate-500">Réf. décisionnaire : {row.actorId.slice(0,8)}</p></article>)}</div>}
 {version>20&&<p className="mt-3 text-xs text-slate-500">Les 20 décisions les plus récentes sont affichées.</p>}
 </section>;
}
const size=(n:number)=>new Intl.NumberFormat("fr-FR",{maximumFractionDigits:1}).format(n/1024)+" Ko";
export function R25FamilyList({rows,busy,activeId,onDownload}:{rows:R25Document[];busy:boolean;activeId:string|null;onDownload:(doc:R25Document)=>void}){
 return <div className="grid gap-4 xl:grid-cols-2">{rows.map(doc=><article key={doc.publicationId} className="sn-card min-w-0 overflow-hidden border-l-4 border-l-indigo-600 p-5">
 <div className="flex flex-wrap items-start justify-between gap-3"><span className="rounded-full bg-emerald-100 px-3 py-1 text-xs font-semibold text-emerald-900">Disponible · Spécimen</span><span className="text-xs font-semibold text-slate-600">PDF · R{doc.revision} · {size(doc.bytes)}</span></div>
 <h3 className="mt-4 break-words text-xl font-extrabold text-slate-950">Bulletin · {doc.periodName}</h3><p className="mt-2 break-words font-semibold text-slate-800">{doc.studentName}</p><p className="mt-2 break-words text-sm leading-6 text-slate-600">{doc.schoolName} · {doc.className}</p><p className="text-sm text-slate-600">Année {doc.schoolYearName} · Révision {doc.revision}</p><p className="mt-2 text-xs text-slate-500">Publié le {formatR25Date(doc.publishedAt)} (Abidjan)</p>
 <div className="mt-5 border-t border-slate-100 pt-4"><button type="button" className="sn-btn-primary w-full sm:w-auto" disabled={busy} aria-label={"Télécharger le bulletin R"+doc.revision+" · "+doc.studentName+" · "+doc.periodName} onClick={()=>onDownload(doc)}>{activeId===doc.publicationId?"Vérification en cours…":"Télécharger le bulletin"}</button><p className="mt-2 text-xs text-slate-500">Le fichier et vos droits sont vérifiés avant transmission.</p></div>
 </article>)}</div>;
}
