import React,{useState} from "react";
import {createRoot} from "react-dom/client";
import {MemoryRouter,Routes,Route} from "react-router-dom";
import R25PublicationGate from "@/features/official-documents/pages/R25PublicationGate";
import {SCHOOLNET_R25_RELEASED} from "@/features/official-documents/lib/r25PublicationRelease";
import "@/index.css";
import {accounts,FixtureAuth} from "./fixtureAuth.jsx";
import {resetAdminFixture,concurrentFixtureEvent,adminAudit} from "./fixtureAdminApi.js";
if(!import.meta.env.DEV||location.origin!=="http://127.0.0.1:5177"||SCHOOLNET_R25_RELEASED!==false)throw Error("R25_VISUAL_LOOPBACK_ONLY");
Object.defineProperty(window,"__r25VisualAudit",{value:adminAudit,writable:false,configurable:false});
const labels={open:"Ouverture pédagogique",simplified:"Circuit simplifié R1",advanced:"Circuit avancé R2",reopened:"Réouverture R1 après retrait",suspended:"Établissement suspendu",stale:"Décision devenue obsolète",config:"Configuration initiale"};
function Lab(){
 const [actor,setActor]=useState("admin"),[scenario,setScenario]=useState("open"),[event,setEvent]=useState(false);
 return <div style={{maxWidth:1300,margin:"0 auto",padding:16,boxSizing:"border-box"}}>
  <aside className="mb-4 space-y-2 rounded-xl border border-amber-300 bg-amber-50 p-4">
   <strong>LABORATOIRE R2.5 — DONNÉES FICTIVES</strong><p className="text-sm">Composants réels, transport simulé, aucun accès hébergé.</p>
   <label className="block text-sm">Acteur de test<select className="block w-full rounded border bg-white p-2" value={actor} onChange={e=>setActor(e.target.value)}>{Object.entries(accounts).map(([key,a])=><option key={key} value={key}>{a.label}</option>)}</select></label>
   <label className="block text-sm">Scénario de recette<select className="block w-full rounded border bg-white p-2" value={scenario} onChange={e=>{resetAdminFixture(e.target.value);setEvent(false);setScenario(e.target.value);}}>{Object.entries(labels).map(([key,label])=><option key={key} value={key}>{label}</option>)}</select></label>
   {scenario==="stale"&&<button className="sn-btn-ghost" disabled={event} onClick={()=>{concurrentFixtureEvent();setEvent(true);}}>Simuler un événement concurrent</button>}
  </aside>
  <FixtureAuth.Provider value={{user:accounts[actor],loading:false}}>
   <MemoryRouter key={actor+"|"+scenario} initialEntries={[scenario==="config"?"/app/admin/r25-publication-settings":"/app/admin/r25-publication-administration"]}>
    <Routes>
     <Route path="/app/admin/r25-publication-settings" element={<R25PublicationGate role="admin"/>}/>
     <Route path="/app/admin/r25-publication-administration" element={<R25PublicationGate role="admin" administration/>}/>
     <Route path="*" element={<p role="status">Accès au laboratoire refusé pour cet acteur.</p>}/>
    </Routes>
   </MemoryRouter>
  </FixtureAuth.Provider>
 </div>;
}
createRoot(document.getElementById("root")).render(<Lab/>);
