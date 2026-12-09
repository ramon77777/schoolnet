import {useState,type ReactNode} from "react";
import {formatR25Date} from "../lib/r25PublicationUiModel";
import {packageLabel,subjectLabel,type PedAction,type PedDetail,type PedIdentity,type PedIdentityInput,type PedDecision,type PedAttendance,type PedPreview} from "../lib/r25PedagogicalModel";
import {inputClass} from "../lib/r25AdminPresentation";

const show=(v:string|number|null)=>v===null?"Non renseigné":String(v);
const score=(v:number|null)=>v===null?"—":v.toLocaleString("fr-FR",{minimumFractionDigits:2,maximumFractionDigits:2});
const genderLabel=(v:PedIdentity["schoolGender"])=>v===null?"Non renseigné":v==="male"?"Masculin":"Féminin";
const repeatLabel=(v:PedIdentity["repeatingStatus"])=>v===null?"Non renseigné":v==="yes"?"Oui":"Non";
const distinctions:Record<PedDecision["distinction"],string>={none:"Aucune",honor_roll:"Tableau d’honneur",honor_encouragement:"Encouragements",honor_congratulations:"Félicitations"};
const sanctions:Record<PedDecision["workSanction"],string>={none:"Aucune",warning:"Avertissement",reprimand:"Blâme"};
const councilLabels={none:"Non proposé",proposed:"Proposé",confirmed:"Confirmé",returned:"Retourné",stale:"À revoir : source modifiée"};
const councilActions={proposed:"Proposition",confirmed:"Confirmation",returned:"Retour motivé"};
const empty=(s:string)=>s||null;
function Section({title,children}:{title:string;children:ReactNode}){
 return <section className="sn-card min-w-0 space-y-4 p-4 md:p-5"><h3 className="text-lg font-extrabold text-slate-950">{title}</h3>{children}</section>;
}
function Value({label,value}:{label:string;value:ReactNode}){
 return <div className="min-w-0"><dt className="text-xs font-semibold text-slate-500">{label}</dt><dd className="mt-1 break-words text-sm font-medium text-slate-900">{value}</dd></div>;
}
function Field({label,value,onChange,maxLength,required=false,type="text"}:{label:string;value:string;onChange:(v:string)=>void;maxLength?:number;required?:boolean;type?:string}){
 return <label className="block min-w-0 text-sm font-semibold text-slate-700">{label}<input className={inputClass} type={type} required={required} maxLength={maxLength} value={value} onChange={e=>onChange(e.target.value)}/></label>;
}
function Choice({label,value,options,onChange}:{label:string;value:string;options:Record<string,string>;onChange:(v:string)=>void}){
 return <label className="block min-w-0 text-sm font-semibold text-slate-700">{label}<select className={inputClass} value={value} onChange={e=>onChange(e.target.value)}>{Object.entries(options).map(([k,v])=><option key={k} value={k}>{v}</option>)}</select></label>;
}
function IdentityValues({identity:i}:{identity:PedIdentity}){
 return <dl className="grid gap-3 rounded-xl bg-slate-50 p-4 sm:grid-cols-2">
  <Value label="Nom officiel vérifié" value={show(i.officialName)}/><Value label="Nom du profil" value={show(i.fullName)}/><Value label="Matricule national" value={show(i.nationalMatricule)}/><Value label="Numéro interne" value={show(i.internalEnrollmentNumber)}/><Value label="Date de naissance" value={show(i.birthDate)}/><Value label="Lieu de naissance" value={show(i.birthPlace)}/><Value label="Sexe scolaire" value={genderLabel(i.schoolGender)}/><Value label="Redoublant" value={repeatLabel(i.repeatingStatus)}/><Value label="Photo" value={i.photoState==="recorded"?"Enregistrée":i.photoState==="verification_required"?"À vérifier":"Non fournie"}/><Value label="Version de l’identité" value={i.recordVersion||"Non vérifiée"}/>
 </dl>;
}
function IdentityForm({identity:i,disabled,onStage}:{identity:PedIdentity;disabled:boolean;onStage:(a:PedAction)=>void}){
 const [data,setData]=useState<PedIdentityInput>({officialName:i.officialName??"",nationalMatricule:i.nationalMatricule,birthDate:i.birthDate,birthPlace:i.birthPlace,schoolGender:i.schoolGender,repeatingStatus:i.repeatingStatus,sourceReference:i.sourceReference??"",correctionReason:i.recordId?"":null});
 const [photoAction,setPhotoAction]=useState<"keep"|"remove"|"replace">("keep"),[photo,setPhoto]=useState<File|null>(null),[reading,setReading]=useState(false),[error,setError]=useState("");
 function patch<K extends keyof PedIdentityInput>(k:K,v:PedIdentityInput[K]){setData(d=>({...d,[k]:v}));}
 async function prepare(){
  if(disabled||reading)return;setReading(true);setError("");
  try{
   let photoBase64:string|null=null;
   if(photoAction==="replace"){
    if(!photo||photo.type!=="image/jpeg"||photo.size<64||photo.size>131072)throw Error("PHOTO");
    const bytes=new Uint8Array(await photo.arrayBuffer());
    if(bytes[0]!==255||bytes[1]!==216||bytes[2]!==255||bytes[bytes.length-2]!==255||bytes[bytes.length-1]!==217)throw Error("PHOTO");
    photoBase64=btoa(Array.from(bytes,b=>String.fromCharCode(b)).join(""));
   }
   onStage({kind:"identity",data,photoAction,photoBase64});
  }catch{setError("Photo JPEG invalide ou trop volumineuse. Choisissez un fichier de 128 Kio maximum.");}
  finally{setReading(false);}
 }
 return <form className="space-y-3 border-t border-slate-200 pt-4" onSubmit={e=>{e.preventDefault();void prepare();}}>
  <h4 className="font-bold text-slate-900">{i.recordId?"Rectifier l’identité scolaire":"Vérifier l’identité scolaire"}</h4><p className="text-sm text-slate-600">Utilisez les pièces ou registres scolaires autorisés. Les modifications sont historisées.</p>
  <fieldset disabled={disabled||reading} className="grid min-w-0 gap-3 sm:grid-cols-2">
   <Field label="Nom officiel *" value={data.officialName} onChange={v=>patch("officialName",v)} required maxLength={150}/>
   <Field label="Matricule national" value={data.nationalMatricule??""} onChange={v=>patch("nationalMatricule",empty(v))} maxLength={64}/>
   <Field label="Date de naissance" value={data.birthDate??""} onChange={v=>patch("birthDate",empty(v))} type="date"/>
   <Field label="Lieu de naissance" value={data.birthPlace??""} onChange={v=>patch("birthPlace",empty(v))} maxLength={150}/>
   <Choice label="Sexe scolaire" value={data.schoolGender??""} options={{"":"Non renseigné",female:"Féminin",male:"Masculin"}} onChange={v=>patch("schoolGender",(v||null) as PedIdentityInput["schoolGender"])}/>
   <Choice label="Redoublant" value={data.repeatingStatus??""} options={{"":"Non renseigné",yes:"Oui",no:"Non"}} onChange={v=>patch("repeatingStatus",(v||null) as PedIdentityInput["repeatingStatus"])}/>
   <Field label="Référence du registre ou de la pièce *" value={data.sourceReference} onChange={v=>patch("sourceReference",v)} required maxLength={120}/>
   {i.recordId&&<Field label="Motif de rectification *" value={data.correctionReason??""} onChange={v=>patch("correctionReason",v)} required maxLength={500}/>}
   <Choice label="Photo scolaire" value={photoAction} options={{keep:"Conserver l’état actuel",remove:"Retirer la photo",replace:"Remplacer par une photo JPEG"}} onChange={v=>{setPhotoAction(v as typeof photoAction);setPhoto(null);setError("");}}/>
   {photoAction==="replace"&&<label className="block text-sm font-semibold text-slate-700">Photo JPEG (128 Kio maximum)<input type="file" accept="image/jpeg" required className={inputClass} onChange={e=>setPhoto(e.target.files?.[0]??null)}/></label>}
  </fieldset>{error&&<p role="alert" className="text-sm text-rose-800">{error}</p>}
  <button type="submit" className="sn-btn-primary" disabled={disabled||reading}>{reading?"Vérification du fichier…":"Vérifier et enregistrer l’identité"}</button>
 </form>;
}
function Attendance({value:a}:{value:PedAttendance}){
 return <div className="space-y-2"><p className="text-sm font-semibold">{a.state==="observed"?"Séances observées":a.state==="partial"?"Assiduité partielle — contrôle requis":"Assiduité indéterminée — aucune séance observée"}</p><dl className="grid gap-3 rounded-xl bg-slate-50 p-4 sm:grid-cols-2 lg:grid-cols-3"><Value label="Séances observées" value={a.observedSessions}/><Value label="Présences" value={show(a.present)}/><Value label="Absences justifiées" value={show(a.justifiedAbsences)}/><Value label="Absences non justifiées" value={show(a.unjustifiedAbsences)}/><Value label="Absences en attente" value={show(a.pendingAbsences)}/><Value label="Retards" value={show(a.late)}/></dl><p className="text-xs text-slate-600">Données observées, non certifiées. Une valeur indéterminée n’est pas une absence nulle.</p></div>;
}
function DecisionValues({value:d}:{value:PedDecision}){
 return <dl className="grid gap-3 rounded-xl bg-slate-50 p-4 sm:grid-cols-2"><Value label="Date du conseil" value={d.councilDate}/><Value label="Référence" value={d.reference}/><div className="sm:col-span-2"><Value label="Appréciation du conseil" value={<span className="whitespace-pre-wrap">{d.appreciation}</span>}/></div><Value label="Distinction" value={distinctions[d.distinction]}/><Value label="Sanction travail" value={sanctions[d.workSanction]}/><Value label="Sanction assiduité" value={sanctions[d.attendanceSanction]}/></dl>;
}
function CouncilForm({initial,disabled,onStage}:{initial:PedDecision|null;disabled:boolean;onStage:(a:PedAction)=>void}){
 const [d,setD]=useState<PedDecision>(initial??{councilDate:"",reference:"",appreciation:"",distinction:"none",workSanction:"none",attendanceSanction:"none"});
 function patch<K extends keyof PedDecision>(k:K,v:PedDecision[K]){setD(x=>({...x,[k]:v}));}
 return <form className="space-y-3 border-t border-slate-200 pt-4" onSubmit={e=>{e.preventDefault();if(!disabled)onStage({kind:"council",action:"proposed",decision:d,reason:null});}}>
  <fieldset disabled={disabled} className="grid min-w-0 gap-3 sm:grid-cols-2"><Field label="Date du conseil *" type="date" value={d.councilDate} onChange={v=>patch("councilDate",v)} required/><Field label="Référence du procès-verbal *" value={d.reference} onChange={v=>patch("reference",v)} required maxLength={120}/>
  <label className="block text-sm font-semibold text-slate-700 sm:col-span-2">Appréciation du conseil *<textarea required maxLength={1000} rows={4} className={inputClass} value={d.appreciation} onChange={e=>patch("appreciation",e.target.value)}/></label>
  <Choice label="Distinction" value={d.distinction} options={distinctions} onChange={v=>patch("distinction",v as PedDecision["distinction"])}/>
  <Choice label="Sanction travail" value={d.workSanction} options={sanctions} onChange={v=>patch("workSanction",v as PedDecision["workSanction"])}/>
  <Choice label="Sanction assiduité" value={d.attendanceSanction} options={sanctions} onChange={v=>patch("attendanceSanction",v as PedDecision["attendanceSanction"])}/></fieldset>
  <button type="submit" disabled={disabled} className="sn-btn-primary">Proposer le conseil de classe</button>
 </form>;
}
function CouncilReturn({disabled,onStage}:{disabled:boolean;onStage:(a:PedAction)=>void}){
 const [reason,setReason]=useState("");
 return <form className="space-y-2 rounded-xl border border-slate-200 p-3" onSubmit={e=>{e.preventDefault();if(!disabled&&reason.trim().length>=5)onStage({kind:"council",action:"returned",decision:null,reason});}}><label className="block text-sm font-semibold text-slate-700">Motif du retour du conseil (5 à 2 000 caractères)<textarea className={inputClass} required maxLength={2000} rows={3} value={reason} disabled={disabled} onChange={e=>setReason(e.target.value)}/></label><button type="submit" className="sn-btn-ghost" disabled={disabled||reason.trim().length<5}>Retourner la décision du conseil</button><p className="text-xs text-slate-500">Cette opération ne retourne pas un bulletin déjà soumis.</p></form>;
}
function Preview({value:p,frozen}:{value:PedPreview;frozen:boolean}){
 return <Section title={frozen?"Projection figée du bulletin soumis":"Projection avant soumission"}>
  <p className="text-sm text-slate-600">{frozen?"Les données suivantes proviennent de l’instantané immuable, non des valeurs actuelles.":"Aperçu pédagogique non officiel calculé côté serveur."}</p>
  <IdentityValues identity={p.identity}/>
  <div className="grid grid-cols-2 gap-3"><div className="rounded-xl bg-indigo-50 p-4"><p className="text-xs font-semibold text-indigo-800">Moyenne générale</p><p className="text-2xl font-extrabold text-indigo-950">{score(p.averageOn20)} / 20</p></div><div className="rounded-xl bg-slate-50 p-4"><p className="text-xs font-semibold text-slate-600">Rang</p><p className="text-2xl font-extrabold">{p.rank} / {p.studentCount}</p></div></div>
  <div className="space-y-3">{p.subjects.map(s=><article key={s.subjectId} className="rounded-xl border border-slate-200 p-3"><h4 className="font-bold">{s.subjectName}</h4><p className="text-sm text-slate-600">{score(s.averageOn20)} / 20 · Coef. {s.coefficient}</p>{p.comments.filter(c=>c.subjectId===s.subjectId).map(c=><div key={c.id} className="mt-2 break-words text-sm"><span className="font-semibold">{c.authorName} : </span><span className="whitespace-pre-wrap">{c.body}</span></div>)}</article>)}</div>
  <div><h4 className="font-bold">Appréciation générale</h4>{p.comments.filter(c=>c.subjectId===null).map(c=><p key={c.id} className="mt-2 whitespace-pre-wrap break-words text-sm">{c.body}</p>)}</div>
  <h4 className="font-bold">{frozen?"Conseil de classe figé":"Conseil de classe"}</h4><DecisionValues value={p.council}/><h4 className="font-bold">{frozen?"Assiduité figée":"Assiduité de la projection"}</h4><Attendance value={p.attendance}/>
 </Section>;
}
export function R25PedagogicalView({detail:d,disabled,onStage,renderAppreciation}:{detail:PedDetail;disabled:boolean;onStage:(a:PedAction)=>void;renderAppreciation?:(subjectId:string|null,label:string)=>ReactNode}){
 const [ack,setAck]=useState(false);
 const frozen=d.caseId!==null;
 return <div className="min-w-0 space-y-4">
  <Section title="État du dossier"><p className="text-sm font-semibold">{d.caseState==="approved"?"Bulletin approuvé":d.caseState==="submitted"?"Bulletin soumis":"En préparation pédagogique"}</p><p className="text-sm text-slate-600">{packageLabel(d.packageState)} · Périmètre valide jusqu’au {formatR25Date(d.validUntil)} (Abidjan)</p>
   {!d.policyReady&&<p role="alert" className="rounded-xl bg-amber-50 p-3 text-sm text-amber-950">Politique de bulletin non prête.</p>}
   {frozen&&d.sourceMatches!==true&&<p role="alert" className="rounded-xl bg-amber-50 p-3 text-sm text-amber-950">La source actuelle ne correspond plus au bulletin figé. L’approbation est bloquée. Aucune correction du dossier soumis n’est possible dans cette étape.</p>}
   {d.caseState==="approved"&&<p className="rounded-xl bg-emerald-50 p-3 text-sm text-emerald-900">Approbation pédagogique enregistrée. La préparation du PDF et la publication relèvent de leurs circuits distincts.</p>}
  </Section>
  {!frozen&&<>
   <Section title="Identité scolaire"><IdentityValues identity={d.identity}/>{d.actorRole==="approver"&&d.identity.canEdit&&<IdentityForm identity={d.identity} disabled={disabled} onStage={onStage}/>}</Section>
   <Section title="Résultats et visas des matières">
    {d.subjects.map(s=><article key={s.subjectId} className="space-y-2 rounded-xl border border-slate-200 p-3"><h4 className="break-words font-bold">{s.subjectName}</h4><p className="break-words text-sm text-slate-600">{s.teachers.join(", ")||"Enseignant non renseigné"} · {score(s.averageOn20)} / 20 · Coef. {show(s.coefficient)}</p><p className="text-sm">{subjectLabel(s.state)} · <strong>{subjectLabel(s.visaState)}</strong></p>
     {d.actorRole==="teacher"&&(renderAppreciation?renderAppreciation(s.subjectId,"Appréciation de la matière"): <p className="whitespace-pre-wrap break-words text-sm text-slate-700">{s.appreciation??"Appréciation non renseignée"}</p>)}
     {d.actorRole==="teacher"&&s.canSign&&<button type="button" className="sn-btn-primary" disabled={disabled} onClick={()=>onStage({kind:"visa",subjectId:s.subjectId,action:"signed"})}>Viser la matière</button>}
     {d.actorRole==="teacher"&&s.canRevoke&&<button type="button" className="sn-btn-ghost" disabled={disabled} onClick={()=>onStage({kind:"visa",subjectId:s.subjectId,action:"revoked"})}>Révoquer le visa</button>}
    </article>)}
    <p className="text-xs text-slate-500">Les résultats et coefficients restent en lecture seule. Toute modification d’une appréciation peut rendre les visas ou le conseil obsolètes.</p>
   </Section>
   {d.actorRole==="teacher"&&renderAppreciation&&<Section title="Appréciation générale">{renderAppreciation(null,"Synthèse du professeur principal")}</Section>}
   <Section title="Assiduité actuelle"><Attendance value={d.attendance}/></Section>
   <Section title="Conseil de classe"><p className="text-sm font-semibold">{councilLabels[d.council.state]}</p>{d.council.decision&&<DecisionValues value={d.council.decision}/>}
    {d.actorRole==="teacher"&&d.council.canPropose&&<CouncilForm initial={d.council.decision} disabled={disabled} onStage={onStage}/>}
    {d.actorRole==="approver"&&d.council.canConfirm&&<button type="button" className="sn-btn-primary" disabled={disabled} onClick={()=>onStage({kind:"council",action:"confirmed",decision:null,reason:null})}>Confirmer le conseil de classe</button>}
    {d.actorRole==="approver"&&d.council.canReturn&&<CouncilReturn disabled={disabled} onStage={onStage}/>}
    {d.council.history.length>0&&<details><summary className="cursor-pointer text-sm font-semibold">Historique du conseil ({d.council.history.length})</summary><ol className="mt-2 space-y-2">{d.council.history.map(h=><li key={h.eventId} className="break-words rounded-lg bg-slate-50 p-3 text-sm"><strong>{councilActions[h.action]}</strong> · {h.actorName}<p className="text-xs text-slate-500">{formatR25Date(h.createdAt)}</p>{h.reason&&<p className="whitespace-pre-wrap">{h.reason}</p>}</li>)}</ol></details>}
   </Section>
  </>}
  {d.preview&&<Preview value={d.preview} frozen={frozen}/>}
  {d.actorRole==="teacher"&&d.canSubmit&&d.preview&&<Section title="Soumission pédagogique">{d.requiresAttendanceAck&&<label className="flex items-start gap-2 text-sm"><input type="checkbox" checked={ack} disabled={disabled} onChange={e=>setAck(e.target.checked)}/><span>Je confirme avoir constaté que l’assiduité est indéterminée faute de séances observées.</span></label>}<p className="text-sm text-slate-600">La soumission fige la projection et interdit les modifications directes.</p><button type="button" className="sn-btn-primary" disabled={disabled||(d.requiresAttendanceAck&&!ack)} onClick={()=>onStage({kind:"submit",ack})}>Soumettre le bulletin</button></Section>}
  {d.actorRole==="approver"&&d.canApprove&&d.preview&&d.sourceMatches===true&&<Section title="Approbation pédagogique"><p className="text-sm text-slate-600">Vérifiez la projection figée ci-dessus avant d’approuver. L’approbation ne publie pas le bulletin.</p><button type="button" className="sn-btn-primary" disabled={disabled} onClick={()=>onStage({kind:"approve"})}>Approuver le bulletin</button></Section>}
 </div>;
}
