import {useEffect,useRef,useState} from "react";
import {Link} from "react-router-dom";
import {readR25Documents,downloadR25Document,r25UiError} from "../lib/r25PublicationUiApi";
import {filterDocuments,sameDocument,type R25Viewer,type R25Document} from "../lib/r25PublicationUiModel";
import {R25Header,R25FamilyList} from "../components/R25PublicationViews";
export default function R25FamilyBulletins({viewer,role}:{viewer:R25Viewer;role:"parent"|"student"}){
 const [tick,setTick]=useState(0),[loaded,setLoaded]=useState<{tick:number;rows:R25Document[]|null;error:string|null}|null>(null),[search,setSearch]=useState(""),[activeId,setActiveId]=useState<string|null>(null),[notice,setNotice]=useState<{ok:boolean;text:string}|null>(null);
 const life=useRef<AbortController|null>(null),running=useRef(false),urls=useRef(new Map<string,number>());
 useEffect(()=>{
  const c=new AbortController(),owned=urls.current;life.current=c;
  const refresh=()=>{if(!running.current){setNotice(null);setTick(n=>n+1);}};
  const visible=()=>{if(document.visibilityState==="visible")refresh();};
  window.addEventListener("focus",refresh);document.addEventListener("visibilitychange",visible);
  return()=>{c.abort();window.removeEventListener("focus",refresh);document.removeEventListener("visibilitychange",visible);for(const [url,timer] of owned){clearTimeout(timer);URL.revokeObjectURL(url);}owned.clear();};
 },[]);
 useEffect(()=>{
  const c=new AbortController();
  void readR25Documents(viewer,role,c.signal).then(rows=>{if(!c.signal.aborted)setLoaded({tick,rows,error:null});}).catch(e=>{if(!c.signal.aborted)setLoaded({tick,rows:null,error:r25UiError(e)});});
  return()=>c.abort();
 },[viewer,role,tick]);
 const record=loaded?.tick===tick?loaded:null,docs=record?.rows??null,rows=docs?filterDocuments(docs,search):[];
 const busy=activeId!==null;
 async function download(doc:R25Document){
  const signal=life.current?.signal;
  if(!signal||signal.aborted||running.current||!docs?.some(d=>sameDocument(d,doc)))return;
  running.current=true;setActiveId(doc.publicationId);setNotice(null);
  try{
   const blob=await downloadR25Document(viewer,role,doc,signal);
   if(signal.aborted)return;
   const url=URL.createObjectURL(blob),link=document.createElement("a");
   const timer=window.setTimeout(()=>{URL.revokeObjectURL(url);urls.current.delete(url);},30000);urls.current.set(url,timer);
   link.href=url;link.download="SCHOOLNET-Bulletin-specimen-R"+doc.revision+".pdf";
   document.body.appendChild(link);try{link.click();}finally{link.remove();}
   setNotice({ok:true,text:"Téléchargement du spécimen R"+doc.revision+" lancé. Le fichier a été vérifié."});
  }catch(e){if(!signal.aborted){setNotice({ok:false,text:r25UiError(e)});setTick(n=>n+1);}}
  finally{running.current=false;if(!signal.aborted)setActiveId(null);}
 }
 return <main className="space-y-5 pb-12">
  <R25Header title={role==="parent"?"Bulletins de mes enfants":"Mes bulletins publiés"} description="Consultez la révision publiée et encore autorisée de chaque bulletin de test, sans accès automatique aux anciennes versions."/>
  <Link to={role==="parent"?"/app/parent/report-cards":"/app/student/report-cards"} className="inline-flex text-sm font-semibold text-indigo-700">← Mes bulletins habituels</Link>
  <aside className="rounded-xl border border-amber-200 bg-amber-50 p-4 text-sm leading-6 text-amber-950">Les documents affichés ici sont des spécimens non officiels. Un retrait bloque les nouveaux téléchargements, mais ne supprime pas les copies déjà enregistrées.</aside>
  <section className="sn-card p-5"><div className="flex flex-wrap items-center justify-between gap-3"><h2 className="text-lg font-extrabold text-slate-900">Bulletins disponibles{docs?" ("+docs.length+")":""}</h2><button type="button" className="sn-btn-ghost" disabled={busy||!record} onClick={()=>{setNotice(null);setTick(n=>n+1);}}>Actualiser</button></div>
   {!!docs?.length&&<div className="mt-4"><label className="block text-sm font-semibold text-slate-700" htmlFor="r25-family-search">Rechercher un bulletin</label><input id="r25-family-search" type="search" className="mt-2 w-full rounded-xl border border-slate-300 p-3 text-sm" placeholder={role==="parent"?"Enfant, classe, période, année ou R2":"Classe, période, année ou R2"} value={search} onChange={e=>setSearch(e.target.value)}/></div>}
  </section>
  {notice&&<p role={notice.ok?"status":"alert"} className={notice.ok?"rounded-xl border border-emerald-200 bg-emerald-50 p-4 text-sm text-emerald-950":"rounded-xl border border-rose-200 bg-rose-50 p-4 text-sm text-rose-950"}>{notice.text}</p>}
  {!record&&<p role="status" className="sn-card p-6 text-sm text-slate-600">Recherche des bulletins disponibles…</p>}
  {record?.error&&<p role="alert" className="sn-card p-6 text-sm text-rose-800">{record.error}</p>}
  {docs?.length===0&&<section className="sn-card p-8 text-center"><p className="text-lg font-extrabold text-slate-900">Aucun bulletin de test disponible</p><p className="mt-2 text-sm text-slate-600">Les documents publiés et encore autorisés apparaîtront ici.</p></section>}
  {!!docs?.length&&rows.length===0&&<p className="sn-card p-6 text-sm text-slate-600">Aucun résultat pour cette recherche.</p>}
  <R25FamilyList rows={rows} busy={busy} activeId={activeId} onDownload={d=>void download(d)}/>
 </main>;
}
