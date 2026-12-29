import {useCallback,useEffect,useRef,useState} from "react";
import {Navigate} from "react-router-dom";
import {useAuth} from "@/lib/auth/AuthProvider";
import {FAMILY_INFORMATION_RELEASED} from "@/features/school-life/lib/familyInformationRelease";
import {parentInformation,openParentInformation,type ParentNotice,type ParentDetail} from "@/features/school-life/api/familyInformationApi";
const secondary="rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm font-semibold text-slate-700 disabled:opacity-50";
const primary="rounded-xl bg-blue-600 px-4 py-2 text-sm font-semibold text-white disabled:opacity-50";
const hidden=()=>document.visibilityState==="hidden";
const fmt=(v:string)=>new Intl.DateTimeFormat("fr-FR",{dateStyle:"short",timeStyle:"short",timeZone:"Africa/Abidjan"}).format(new Date(v));
function InformationView(){
 const [rows,setRows]=useState<ParentNotice[]>([]),[detail,setDetail]=useState<ParentDetail|null>(null),[offset,setOffset]=useState(0);
 const [loading,setLoading]=useState(true),[error,setError]=useState("");
 const epoch=useRef(0),selected=useRef<string|null>(null),activeOffset=useRef(0);
 const invalidate=useCallback(()=>{epoch.current++;},[]);
 const load=useCallback(async(next=0,openId:string|null=null)=>{
  const r=++epoch.current;setLoading(true);setError("");setDetail(null);setRows([]);
  try{
   const list=await parentInformation(next);
   if(r!==epoch.current||hidden())return;
   setRows(list);setOffset(next);activeOffset.current=next;
   if(openId&&list.some(n=>n.id===openId)){
    const d=await openParentInformation(openId);
    if(r!==epoch.current||hidden())return;
    setDetail(d);selected.current=openId;setRows(list.map(n=>n.id===d.id?{...n,read_at:d.read_at}:n));
   }else{selected.current=null;if(openId)setError("Cette information n’est plus accessible.");}
  }catch{
   if(r===epoch.current){setRows([]);setDetail(null);selected.current=null;setError("Information indisponible ou accès retiré. Actualisez votre espace.");}
  }finally{if(r===epoch.current)setLoading(false);}
 },[]);
 useEffect(()=>{void load();return invalidate;},[load,invalidate]);
 useEffect(()=>{
  const wake=()=>{if(document.visibilityState==="hidden"){invalidate();setRows([]);setDetail(null);setError("");setLoading(true);}else void load(activeOffset.current,selected.current);};
  document.addEventListener("visibilitychange",wake);window.addEventListener("focus",wake);
  const timer=window.setInterval(()=>{if(selected.current&&document.visibilityState==="visible")void load(activeOffset.current,selected.current);},30000);
  return()=>{document.removeEventListener("visibilitychange",wake);window.removeEventListener("focus",wake);window.clearInterval(timer);};
 },[load,invalidate]);
 return <div className="space-y-5">
  <header className="sn-card bg-gradient-to-r from-blue-50 to-indigo-100 p-6"><h1 className="text-2xl font-bold text-slate-900">Informations scolaires</h1><p className="mt-2 text-sm text-slate-600">Consultez les informations qui vous sont personnellement destinées par l’établissement.</p></header>
  <section className="sn-card p-4 space-y-3">
   <div className="flex flex-wrap justify-between gap-2"><h2 className="font-semibold">Mes informations</h2><button className={secondary} disabled={loading} onClick={()=>void load(offset,selected.current)}>Actualiser</button></div>
   {error&&<p role="alert" className="rounded-xl bg-amber-50 p-3 text-sm text-amber-900">{error}</p>}
   {loading?<p role="status" className="text-sm">Vérification des accès…</p>:rows.length===0?<p className="text-sm">Aucune information accessible.</p>:<ul className="space-y-2">{rows.map(n=><li className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-slate-200 p-3" key={n.id}><div className="min-w-0 break-words"><p className="font-semibold">{n.child_name}</p><p className="text-sm text-slate-600">{n.school_name} · {fmt(n.published_at)}</p><p className="text-xs text-slate-600">{n.read_at?"Consultée":"Nouvelle information"}</p></div><button className={primary} onClick={()=>void load(offset,n.id)}>Consulter</button></li>)}</ul>}
   {!loading&&<div className="flex justify-between"><button className={secondary} disabled={offset===0} onClick={()=>void load(Math.max(0,offset-30))}>Précédent</button><button className={secondary} disabled={rows.length<30} onClick={()=>void load(offset+30)}>Suivant</button></div>}
  </section>
  {detail&&<section className="sn-card min-w-0 space-y-3 p-4" aria-label="Information consultée">
   <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="font-semibold">{detail.child_name}</h2><button className={secondary} onClick={()=>{selected.current=null;setDetail(null);}}>Fermer</button></div>
   <p className="text-sm text-slate-600">{detail.school_name} · Décision du {fmt(detail.decision_date)}</p>
   <p className="whitespace-pre-wrap break-words rounded-xl bg-slate-50 p-4 text-sm text-slate-900">{detail.summary}</p>
   <p className="text-xs text-slate-600">Consultation enregistrée le {fmt(detail.read_at!)}</p>
  </section>}
 </div>;
}
export default function ParentSchoolInformationPage(){
 const {user,loading}=useAuth();
 if(loading)return <p>Chargement…</p>;
 if(!FAMILY_INFORMATION_RELEASED||!user||user.isDemo||user.role!=="parent")return <Navigate to="/app/parent/dashboard" replace/>;
 return <InformationView key={user.id}/>;
}
