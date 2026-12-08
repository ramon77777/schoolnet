import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { createSchoolInviteClient } from "@/lib/supabaseClient";
import { createSchoolInviteFlow } from "../lib/schoolInviteFlow";
import { parseSchoolInvite, passwordChangeMessage } from "../lib/schoolInviteModel";

export default function SchoolInvitePasswordPage(){
  const [invite,setInvite]=useState(()=>parseSchoolInvite(window.location.search,window.location.hash));
  const [status,setStatus]=useState<"link"|"verified"|"invalid"|"done">(invite?"link":"invalid");
  const [email,setEmail]=useState("");
  const [password,setPassword]=useState("");
  const [confirm,setConfirm]=useState("");
  const [busy,setBusy]=useState(false);
  const [error,setError]=useState<string|null>(null);
  const flow=useRef<ReturnType<typeof createSchoolInviteFlow>|null>(null);
  const pending=useRef(false);
  const mounted=useRef(true);
  useEffect(()=>{
    mounted.current=true;
    // Strip sensitive fragments, including obsolete implicit-flow credentials.
    // Keep the router's history state intact. A reload intentionally needs a new link.
    window.history.replaceState(window.history.state,"",window.location.pathname+"?mode=school-invite");
    return ()=>{mounted.current=false;void flow.current?.close();};
  },[]);
  async function verify(){
    if(!invite||pending.current||flow.current)return;
    pending.current=true;setBusy(true);setError(null);
    try{
      const controller=createSchoolInviteFlow(createSchoolInviteClient(),invite);
      flow.current=controller;setInvite(null);
      const result=await controller.verify();
      if(mounted.current){setEmail(result.email);setStatus("verified");}
    }catch{
      if(mounted.current){setStatus("invalid");setError("Invitation invalide, expirée ou déjà utilisée. Demandez un nouveau lien à l'administration.");}
    }finally{pending.current=false;if(mounted.current)setBusy(false);}
  }
  async function submit(event:FormEvent<HTMLFormElement>){
    event.preventDefault();
    if(pending.current||status!=="verified"||!flow.current)return;
    if(password.length<12){setError("Le mot de passe doit contenir au moins 12 caractères.");return;}
    if(password!==confirm){setError("Les deux mots de passe ne correspondent pas.");return;}
    pending.current=true;setBusy(true);setError(null);
    try{
      await flow.current.changePassword(password);
      if(mounted.current){setStatus("done");setPassword("");setConfirm("");}
    }catch(e){
      if(mounted.current){
        setError(passwordChangeMessage(e));setPassword("");setConfirm("");
        const code=typeof e==="object"&&e!==null&&"code" in e?e.code:"";
        if(code!=="same_password"&&code!=="weak_password")setStatus("invalid");
      }
    }finally{pending.current=false;if(mounted.current)setBusy(false);}
  }
  const button="inline-flex rounded-xl bg-blue-600 px-5 py-3 font-semibold text-white hover:bg-blue-700 disabled:opacity-50";
  const field="w-full rounded-xl border border-slate-200 px-4 py-3 text-sm outline-none focus:border-blue-500 focus:ring-2 focus:ring-blue-100";
  if(status==="done")return <div className="space-y-5"><div className="rounded-2xl border border-emerald-200 bg-emerald-50 p-5 text-sm text-emerald-900"><strong className="block text-lg">Mot de passe enregistré</strong><p className="mt-2">Connectez-vous avec l'adresse e-mail de ce compte et votre nouveau mot de passe, dans une session distincte si un autre compte est ouvert.</p></div><Link to="/auth/login" className={button}>Se connecter</Link></div>;
  if(status==="invalid")return <div className="space-y-5"><p role="alert" className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-900">{error??"Ce lien d'activation n'est pas compatible, a expiré ou a déjà été utilisé. Demandez un nouveau lien personnel à l'administration."}</p><Link to="/auth/login" className={button}>Retour à la connexion</Link></div>;
  if(status==="link")return <div className="space-y-5"><p className="text-sm leading-6 text-slate-600">Vérifiez votre invitation personnelle. Une session d'activation indépendante sera ouverte sans utiliser les autres comptes SCHOOLNET de ce navigateur.</p><button type="button" disabled={busy||!invite} onClick={()=>void verify()} className={button}>{busy?"Vérification…":"Vérifier mon invitation"}</button></div>;
  return <form className="space-y-5" onSubmit={event=>void submit(event)}>
    <p className="rounded-xl bg-blue-50 p-3 text-sm text-blue-900 break-all">Compte invité vérifié : <strong>{email}</strong></p>
    <p className="text-sm leading-6 text-slate-600">Choisissez un mot de passe personnel de 12 caractères minimum.</p>
    <label className="block space-y-2"><span className="text-sm font-semibold">Nouveau mot de passe</span><input type="password" autoComplete="new-password" minLength={12} required disabled={busy} value={password} onChange={e=>setPassword(e.target.value)} className={field}/></label>
    <label className="block space-y-2"><span className="text-sm font-semibold">Confirmer le mot de passe</span><input type="password" autoComplete="new-password" minLength={12} required disabled={busy} value={confirm} onChange={e=>setConfirm(e.target.value)} className={field}/></label>
    {error&&<p role="alert" className="rounded-xl border border-red-200 bg-red-50 p-3 text-sm text-red-700">{error}</p>}
    <button type="submit" disabled={busy||!password||!confirm} className={button}>{busy?"Enregistrement…":"Définir mon mot de passe"}</button>
  </form>;
}
