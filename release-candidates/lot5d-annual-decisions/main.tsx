import {useMemo,useState,type FormEvent} from "react";
import {createRoot} from "react-dom/client";
import ScopedAnnualDecisionsCandidate from "../../src/features/enrollments/components/ScopedAnnualDecisionsCandidate";
import {createAnnualCandidateApi,type AnnualActor} from "../../src/features/enrollments/lib/scopedAnnualDecisions";
import "../../src/index.css";
type Bootstrap={role:AnnualActor;source_year:string;target_year:string;source_name:string;target_name:string;can_write_enrollments:false};
type Session={token:string;bootstrap:Bootstrap};
const labels:Record<AnnualActor,string>={admin:"Super Administrateur",school_admin:"Responsable d’établissement",parent:"Parent / Tuteur"};
const uuid=(v:unknown)=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
function isBootstrap(v:unknown):v is Bootstrap{
 if(!v||typeof v!=="object")return false;
 const r=v as Partial<Bootstrap>;
 return !!r.role&&Object.hasOwn(labels,r.role)&&uuid(r.source_year)&&uuid(r.target_year)&&typeof r.source_name==="string"&&typeof r.target_name==="string"&&r.can_write_enrollments===false;
}
async function invoke(token:string,name:string,args:Record<string,unknown>){
 const r=await fetch("/api/lot5d/annual",{method:"POST",headers:{"content-type":"application/json",authorization:"Bearer "+token},body:JSON.stringify({name,args}),cache:"no-store",signal:AbortSignal.timeout(12000)});
 if(!r.ok)throw Object.assign(Error(r.status===401?"Session expirée ou révoquée. Reconnectez-vous.":r.status===403?"Accès refusé.":r.status===409?"Décision modifiée : actualisez.":r.status===422?"Décision ou préparation à vérifier.":"Service de recette indisponible."),{status:r.status});
 return r.json() as Promise<unknown>;
}
export default function App(){
 const [session,setSession]=useState<Session|null>(null);
 const [email,setEmail]=useState("");const [password,setPassword]=useState("");
 const [error,setError]=useState("");const [busy,setBusy]=useState(false);
 const api=useMemo(()=>session?createAnnualCandidateApi(async(name,args)=>{
  try{return await invoke(session.token,name,args);}catch(e){
   if(e instanceof Error&&"status" in e&&e.status===401){setSession(null);setError("Session expirée ou révoquée. Reconnectez-vous.");}
   throw e;
  }
 }):null,[session]);
 async function signIn(e:FormEvent){e.preventDefault();setBusy(true);setError("");
  try{
   const r=await fetch("/auth/v1/token?grant_type=password",{method:"POST",headers:{"content-type":"application/json"},body:JSON.stringify({email,password}),cache:"no-store",signal:AbortSignal.timeout(10000)});
   if(!r.ok)throw Error("Connexion refusée.");
   const token=(await r.json()).access_token;
   if(typeof token!=="string")throw Error("Session invalide.");
   const bootstrap=await invoke(token,"annual_bootstrap_v9",{});
   if(!isBootstrap(bootstrap))throw Error("Périmètre non vérifié.");
   setSession({token,bootstrap});
  }catch(e){setError(e instanceof Error?e.message:"Connexion impossible.");}
  finally{setPassword("");setBusy(false);}
 }
 async function logout(){if(!session)return;setBusy(true);
  try{const r=await fetch("/auth/v1/logout?scope=local",{method:"POST",headers:{authorization:"Bearer "+session.token},cache:"no-store",signal:AbortSignal.timeout(8000)});if(!r.ok)throw Error("Révocation distante non confirmée.");}
  catch{setError("Session locale fermée. La révocation distante doit être vérifiée.");}
  finally{setSession(null);setEmail("");setPassword("");setBusy(false);}
 }
 return <main className="min-h-screen bg-background text-foreground">
  <header className="border-b bg-card p-4"><div className="mx-auto flex max-w-6xl flex-wrap items-center justify-between gap-3"><div><strong className="text-xl">SCHOOLNET</strong><p className="text-sm text-muted-foreground">Recette annuelle isolée · données fictives</p></div>{session&&<div className="flex items-center gap-3"><span className="text-sm">{labels[session.bootstrap.role]}</span><button type="button" disabled={busy} onClick={()=>void logout()} className="rounded-md border px-3 py-2 text-sm">Déconnexion</button></div>}</div></header>
  {!session&&<form onSubmit={signIn} className="m-4 mx-auto max-w-md space-y-4 rounded-xl border bg-card p-5"><h1 className="text-xl font-semibold">Connexion à la recette</h1>
  <label className="block text-sm">Adresse e-mail<input className="mt-1 block w-full rounded-md border bg-background p-2" type="email" value={email} onChange={e=>setEmail(e.target.value)} required/></label>
  <label className="block text-sm">Mot de passe<input className="mt-1 block w-full rounded-md border bg-background p-2" type="password" value={password} onChange={e=>setPassword(e.target.value)} required/></label>
  {error&&<p role="alert" className="text-sm text-destructive">{error}</p>}
  <button type="submit" disabled={busy} className="w-full rounded-md bg-primary px-4 py-2 text-primary-foreground">Se connecter</button></form>}
  {session&&api&&<ScopedAnnualDecisionsCandidate key={session.token} api={api} role={session.bootstrap.role} sourceYear={session.bootstrap.source_year} targetYear={session.bootstrap.target_year} title={session.bootstrap.source_name+" → "+session.bootstrap.target_name}/>}
 </main>;
}
createRoot(document.getElementById("root")!).render(<App/>);
