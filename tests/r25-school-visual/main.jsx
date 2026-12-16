import React,{useState} from "react";
import {createRoot} from "react-dom/client";
import {MemoryRouter,Routes,Route} from "react-router-dom";
import R25PublicationGate from "@/features/official-documents/pages/R25PublicationGate";
import {SCHOOLNET_R25_RELEASED} from "@/features/official-documents/lib/r25PublicationRelease";
import "@/index.css";
import {accounts,FixtureAuth} from "./fixtureAuth.jsx";
import {resetSchoolFixture,concurrentSchoolEvent,schoolAudit} from "./fixtureSchoolApi.js";
if(!import.meta.env.DEV||location.origin!=="http://127.0.0.1:5178"||SCHOOLNET_R25_RELEASED!==false)throw Error("R25_VISUAL_LOOPBACK_ONLY");
Object.defineProperty(window,"__r25SchoolAudit",{value:schoolAudit,writable:false,configurable:false});
const labels={simple:"Publication simplifiée R1",advanced:"Publication avancée R2",stale:"Décision devenue obsolète",uncertain:"Réponse perdue", "ped-review":"Approbation R2","ped-stale":"Source pédagogique obsolète","ped-refusal":"Refus R2","ped-published":"Réouverture avant retrait","ped-abandon":"Réouverture avant abandon","ped-reopen":"Réouverture après retrait","ped-pdf":"PDF et visa R2"};
function Lab(){
 const [actor,setActor]=useState("approver"),[scenario,setScenario]=useState("simple"),[event,setEvent]=useState(false);
 return <div style={{maxWidth:1300,margin:"0 auto",padding:16,boxSizing:"border-box"}}>
  <aside className="mb-4 space-y-2 rounded-xl border border-amber-300 bg-amber-50 p-4">
   <strong>LABORATOIRE R2.5 — DONNÉES FICTIVES</strong><p className="text-sm">Composants réels, transport simulé, aucun accès hébergé.</p>
   <label className="block text-sm">Acteur de test<select className="block w-full rounded border bg-white p-2" value={actor} onChange={e=>setActor(e.target.value)}>{Object.entries(accounts).map(([key,a])=><option key={key} value={key}>{a.label}</option>)}</select></label>
   <label className="block text-sm">Scénario de recette<select className="block w-full rounded border bg-white p-2" value={scenario} onChange={e=>{resetSchoolFixture(e.target.value);setEvent(false);setScenario(e.target.value);}}>{Object.entries(labels).map(([key,label])=><option key={key} value={key}>{label}</option>)}</select></label>
   {scenario==="stale"&&<button className="sn-btn-ghost" disabled={event} onClick={()=>{concurrentSchoolEvent();setEvent(true);}}>Simuler un événement concurrent</button>}
  </aside>
  <FixtureAuth.Provider value={{user:accounts[actor],loading:false}}>
   <MemoryRouter key={actor+"|"+scenario} initialEntries={[scenario.startsWith("ped-")?"/app/school/r25-pedagogical":"/app/school/r25-publication"]}>
    <Routes>
     <Route path="/app/school/r25-publication-settings" element={<R25PublicationGate role="school_admin"/>}/>
     <Route path="/app/school/r25-publication" element={<R25PublicationGate role="school_admin" operator/>}/>
     <Route path="/app/school/r25-pedagogical" element={<R25PublicationGate role="school_admin" pedagogical/>}/>
     <Route path="*" element={<p role="status">Accès au laboratoire refusé pour cet acteur.</p>}/>
    </Routes>
   </MemoryRouter>
  </FixtureAuth.Provider>
 </div>;
}
createRoot(document.getElementById("root")).render(<Lab/>);
