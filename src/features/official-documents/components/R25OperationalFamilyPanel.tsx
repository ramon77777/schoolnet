import {Link} from "react-router-dom";
import {canOpenPublicationPilot} from "../lib/hostedPublicationApi";
import {useEffect,useRef,useState} from "react";
import {useAuth} from "@/lib/auth/AuthProvider";
import {supabase} from "@/lib/supabaseClient";
import {isRecord,isUuid} from "../lib/pedagogicalBulletinDraftModel";
import {operationalR25Enabled} from "../lib/r25OperationalApi";
type Item={publicationId:string;studentName:string;schoolName:string;yearName:string;periodName:string;publishedAt:string};
function parse(v:unknown):Item[]{
 if(!Array.isArray(v)||!v.every(x=>isRecord(x)&&isUuid(x.publicationId)&&[x.studentName,x.schoolName,x.yearName,x.periodName,x.publishedAt].every(y=>typeof y==="string")))throw Error("R25_FAMILY");
 return v as Item[];
}
export default function R25OperationalFamilyPanel(){
 const {user}=useAuth();
 if(!operationalR25Enabled()||!user?.id||user.isDemo||!(user.role==="parent"||user.role==="student"))return null;
 return <Family key={user.id} actorId={user.id} archivePath={canOpenPublicationPilot(user,user.role)?"/app/"+user.role+"/published-bulletins":undefined}/>;
}
function Family({actorId,archivePath}:{actorId:string;archivePath?:string}){
 const [items,setItems]=useState<Item[]>([]),[message,setMessage]=useState(""),[tick,setTick]=useState(0),[pending,setPending]=useState(false);
 const lifetime=useRef<AbortController|null>(null),running=useRef(false);
 useEffect(()=>{
  const c=new AbortController();lifetime.current=c;
  void (async()=>{try{const {data,error}=await supabase.rpc("schoolnet_r25_operational_family").abortSignal(c.signal);if(error)throw error;
   if(!c.signal.aborted)setItems(parse(data));
  }catch{if(!c.signal.aborted){setItems([]);setMessage("Les bulletins V2 ne sont pas disponibles pour le moment.");}}})();
  return()=>c.abort();
 },[actorId,tick]);
 function refresh(){setItems([]);setTick(t=>t+1);}
 async function download(id:string){
  const signal=lifetime.current?.signal;if(!signal||signal.aborted||running.current)return;
  running.current=true;setPending(true);setMessage("");
  try{
   const before=await supabase.auth.getUser();if(before.error||before.data.user?.id!==actorId||signal.aborted)throw Error("R25_ACTOR");
   const r=await supabase.functions.invoke("schoolnet-r25-family-download/operational",{body:{publicationId:id},signal});
   if(r.error||!(r.data instanceof Blob)||r.data.type!=="application/pdf"||r.data.size<500||r.data.size>1048576)throw Error("R25_PDF");
   const bytes=await r.data.arrayBuffer(),sha=r.response?.headers.get("x-schoolnet-sha256");
   const got=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes)),b=>b.toString(16).padStart(2,"0")).join("");
   const after=await supabase.auth.getUser();
   if(after.error||after.data.user?.id!==actorId||signal.aborted||got!==sha||new TextDecoder().decode(bytes.slice(0,5))!=="%PDF-")throw Error("R25_PDF");
   const url=URL.createObjectURL(new Blob([bytes],{type:"application/pdf"})),a=document.createElement("a");a.href=url;a.download="SCHOOLNET-bulletin.pdf";a.click();window.setTimeout(()=>URL.revokeObjectURL(url),10000);
  }catch{if(!signal.aborted){setMessage("Bulletin indisponible ou accès retiré.");refresh();}}
  finally{running.current=false;if(!signal.aborted)setPending(false);}
 }
 return <section className="sn-card space-y-3 p-4"><div className="flex justify-between gap-2 items-center"><h2 className="font-bold">Bulletins validés V2</h2><button type="button" className="sn-btn-ghost" disabled={pending} onClick={refresh}>Actualiser</button></div>
  {message&&<p role="status" className="text-sm">{message}</p>}
  {!items.length?<p className="text-sm text-slate-600">Aucun bulletin V2 disponible.</p>:items.map(x=><div key={x.publicationId} className="rounded-lg border p-3 flex flex-wrap justify-between gap-2 items-center"><div><p className="font-semibold">{x.studentName}</p><p className="text-sm text-slate-600">{x.schoolName} · {x.yearName} · {x.periodName}</p></div><button type="button" className="sn-btn-primary" disabled={pending} onClick={()=>void download(x.publicationId)}>Télécharger le bulletin PDF</button></div>)}
  <p className="text-xs text-slate-600">Documents validés dans SCHOOLNET, à signer et cacheter par l’établissement.</p>
  {archivePath&&<Link className="text-xs text-slate-600 underline" to={archivePath}>Archives des spécimens</Link>}
 </section>;
}
