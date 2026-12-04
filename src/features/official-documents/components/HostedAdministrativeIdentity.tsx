import {useEffect,useState,type FormEvent} from "react";
import {type DraftScope} from "../lib/pedagogicalBulletinDraftModel";
import {isIdentityForm,type HostedIdentityAttendance,type IdentityForm,type PhotoAction} from "../lib/hostedIdentityAttendanceModel";
import {normalizeSchoolPhoto,readHostedIdentityPhoto,saveHostedIdentity} from "../lib/hostedIdentityAttendanceApi";
const blankToNull=(s:string)=>s.trim()||null;
export default function HostedAdministrativeIdentity({scope,studentId,data,onSaved}:{scope:DraftScope;studentId:string;data:HostedIdentityAttendance;onSaved:()=>void}){
 const i=data.identity;
 const [editing,setEditing]=useState(false);
 const [form,setForm]=useState({officialName:i.officialName??"",nationalMatricule:i.nationalMatricule??"",birthDate:i.birthDate??"",birthPlace:i.birthPlace??"",schoolGender:i.schoolGender??"",repeatingStatus:i.repeatingStatus??"",sourceReference:i.sourceReference??"",correctionReason:""});
 const [photoAction,setPhotoAction]=useState<PhotoAction>("keep");
 const [photo,setPhoto]=useState<string|null>(null);
 const [photoUrl,setPhotoUrl]=useState<string|null>(null);
 const [photoError,setPhotoError]=useState(false);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState("");
 const {schoolId,schoolYearId,classId,periodId}=scope;
 useEffect(()=>{
  if(i.photoState!=="recorded")return;
  let active=true;let url:string|undefined;
  void readHostedIdentityPhoto({schoolId,schoolYearId,classId,periodId},studentId,data).then(blob=>{
   if(!active)return;url=URL.createObjectURL(blob);setPhotoUrl(url);setPhotoError(false);
  }).catch(()=>{if(active)setPhotoError(true);});
  return()=>{active=false;if(url)URL.revokeObjectURL(url);};
 },[schoolId,schoolYearId,classId,periodId,studentId,data,i.photoState]);
 const update=(field:keyof typeof form,value:string)=>setForm(prev=>({...prev,[field]:value}));
 const payload:IdentityForm={officialName:form.officialName.trim(),nationalMatricule:blankToNull(form.nationalMatricule),birthDate:blankToNull(form.birthDate),birthPlace:blankToNull(form.birthPlace),schoolGender:form.schoolGender==="female"||form.schoolGender==="male"?form.schoolGender:null,repeatingStatus:form.repeatingStatus==="yes"||form.repeatingStatus==="no"?form.repeatingStatus:null,sourceReference:form.sourceReference.trim(),correctionReason:i.recordVersion===0?null:blankToNull(form.correctionReason)};
 const valid=i.canEdit&&isIdentityForm(payload,i.recordVersion>0)&&(photoAction!=="replace"||photo!==null);
 async function selectPhoto(file:File|undefined){
  if(!file||busy)return;setBusy(true);setError("");
  try{const normalized=await normalizeSchoolPhoto(file);setPhoto(normalized);setPhotoAction("replace");}catch{setError("Photo refusée : vérifier le format, la taille et les dimensions.");}
  finally{setBusy(false);}
 }
 async function submit(event:FormEvent<HTMLFormElement>){
  event.preventDefault();if(busy||!valid||!window.confirm("Confirmer les données scolaires à partir de la pièce justificative indiquée ? Une version sera conservée dans l’historique."))return;
  setBusy(true);setError("");
  try{await saveHostedIdentity(scope,studentId,data,payload,photoAction,photoAction==="replace"?photo:null);onSaved();}
  catch(e){const code=(e as {code?:string})?.code;setError(code==="PT409"?"La fiche a changé. Actualisez avant de réessayer.":code==="42501"?"Action refusée : vérifiez les habilitations.":"Enregistrement non confirmé. Vérifiez les données puis actualisez.");}
  finally{setBusy(false);}
 }
 return <div className="rounded-lg border p-3 space-y-3">
  <div className="flex flex-wrap items-start gap-3">
   <div className="w-20 h-24 rounded border bg-slate-100 overflow-hidden flex items-center justify-center text-xs text-center text-slate-600">{photoUrl&&!photoError?<img className="h-full w-full object-contain" src={photoUrl} alt="Photo scolaire enregistrée" onError={()=>setPhotoError(true)}/>:i.photoState==="recorded"?"Photo indisponible":"Sans photo scolaire"}</div>
   <div className="flex-1 min-w-0"><h5 className="font-semibold">Fiche administrative scolaire</h5><p className="text-sm font-semibold break-words">{i.officialName??i.fullName??"Identité non renseignée"}</p>
    <p className="text-xs text-slate-600">{i.recordVersion===0?"Aucune fiche vérifiée par le responsable.":"Version "+i.recordVersion+" · saisie déclarée contrôlée par le responsable."}</p>
    {i.sourceReference&&<p className="text-xs break-words">Référence : {i.sourceReference}</p>}
   </div>
   {i.canEdit&&!editing&&<button type="button" className="sn-btn-primary" onClick={()=>setEditing(true)}>{i.recordVersion===0?"Renseigner la fiche":"Corriger la fiche"}</button>}
  </div>
  {editing&&i.canEdit&&<form className="space-y-3" onSubmit={event=>void submit(event)}>
   <p className="text-xs text-slate-600">Ne saisir que les données contrôlées sur le dossier scolaire. Laisser vide si inconnu. La photo de profil personnelle n’est jamais utilisée automatiquement.</p>
   <fieldset disabled={busy} className="grid grid-cols-1 sm:grid-cols-2 gap-3">
    <label className="text-sm">Nom et prénoms officiels *<input className="sn-input w-full" value={form.officialName} maxLength={150} required onChange={e=>update("officialName",e.target.value)}/></label>
    <label className="text-sm">Matricule national<input className="sn-input w-full" value={form.nationalMatricule} maxLength={64} onChange={e=>update("nationalMatricule",e.target.value)}/></label>
    <label className="text-sm">Date de naissance<input className="sn-input w-full" type="date" min="1900-01-01" max={new Date().toISOString().slice(0,10)} value={form.birthDate} onChange={e=>update("birthDate",e.target.value)}/></label>
    <label className="text-sm">Lieu de naissance<input className="sn-input w-full" value={form.birthPlace} maxLength={150} onChange={e=>update("birthPlace",e.target.value)}/></label>
    <label className="text-sm">Sexe scolaire<select className="sn-input w-full" value={form.schoolGender} onChange={e=>update("schoolGender",e.target.value)}><option value="">Non renseigné</option><option value="female">Féminin</option><option value="male">Masculin</option></select></label>
    <label className="text-sm">Redoublant<select className="sn-input w-full" value={form.repeatingStatus} onChange={e=>update("repeatingStatus",e.target.value)}><option value="">Non renseigné</option><option value="yes">Oui</option><option value="no">Non</option></select></label>
    <label className="text-sm sm:col-span-2">Référence du dossier justificatif *<input className="sn-input w-full" value={form.sourceReference} maxLength={120} required onChange={e=>update("sourceReference",e.target.value)} /></label>
    {i.recordVersion>0&&<label className="text-sm sm:col-span-2">Motif de correction *<textarea className="sn-input w-full" maxLength={500} required value={form.correctionReason} onChange={e=>update("correctionReason",e.target.value)}/></label>}
    <label className="text-sm sm:col-span-2">Photo d’identité scolaire (JPEG, PNG, WebP · 3 Mo max)<input type="file" accept="image/jpeg,image/png,image/webp" className="sn-input w-full" onChange={e=>{const file=e.target.files?.[0];e.target.value="";void selectPhoto(file);}}/></label>
    <div className="sm:col-span-2 flex flex-wrap items-center gap-2">
     {photoAction==="replace"&&photo&&<img src={"data:image/jpeg;base64,"+photo} className="w-16 h-20 object-contain rounded border" alt="Photo sélectionnée, non enregistrée"/>}
     <span className="text-xs">{photoAction==="replace"?"Nouvelle photo sélectionnée":photoAction==="remove"?"Retrait prévu":"Photo actuelle conservée"}</span>
     {i.photoState==="recorded"&&<button type="button" className="sn-btn-ghost" onClick={()=>{setPhotoAction("remove");setPhoto(null);}}>Retirer la photo scolaire</button>}
     {photoAction!=="keep"&&<button type="button" className="sn-btn-ghost" onClick={()=>{setPhotoAction("keep");setPhoto(null);}}>Annuler la modification photo</button>}
    </div>
   </fieldset>
   {error&&<p role="alert" className="text-sm text-red-700">{error}</p>}
   <div className="flex flex-wrap gap-2"><button type="submit" className="sn-btn-primary" disabled={busy||!valid}>{busy?"Traitement…":"Enregistrer la fiche"}</button><button type="button" className="sn-btn-ghost" disabled={busy} onClick={()=>{setEditing(false);setForm({officialName:i.officialName??"",nationalMatricule:i.nationalMatricule??"",birthDate:i.birthDate??"",birthPlace:i.birthPlace??"",schoolGender:i.schoolGender??"",repeatingStatus:i.repeatingStatus??"",sourceReference:i.sourceReference??"",correctionReason:""});setPhoto(null);setPhotoAction("keep");setError("");}}>Annuler</button></div>
  </form>}
 </div>;
}
