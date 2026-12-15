import React,{useState} from "react";
import {createRoot} from "react-dom/client";
import {MemoryRouter,Routes,Route} from "react-router-dom";
import R25PublicationGate from "@/features/official-documents/pages/R25PublicationGate";
import {SCHOOLNET_R25_RELEASED} from "@/features/official-documents/lib/r25PublicationRelease";
import "@/index.css";
import {accounts,FixtureAuth} from "./fixtureAuth.jsx";
import {resetTeacherFixture,simulateTeacherExternal,teacherAudit} from "./teacher-state.mjs";
if(!import.meta.env.DEV||location.origin!=="http://127.0.0.1:5179"||SCHOOLNET_R25_RELEASED!==false)throw Error("R25_VISUAL_LOOPBACK_ONLY");
Object.defineProperty(window,"__r25TeacherAudit",{value:teacherAudit,writable:false,configurable:false});
const labels={draft:"Préparation initiale R1",correction:"Correction demandée R1",refusal:"Bulletin R1 refusé",reopened:"Réouverture autorisée R2",published:"Bulletin R1 publié — réouverture interdite",limit:"Limite R50",stale:"Modification concurrente",expired:"Périmètre expiré"};
function Lab(){
 const [actor,setActor]=useState("teacher"),[scenario,setScenario]=useState("draft"),[simulation,setSimulation]=useState("");
 function external(kind){try{simulateTeacherExternal(kind);setSimulation("Événement fictif enregistré. Actualisez le dossier.");}catch{setSimulation("Événement fictif refusé.");}}
 return <div style={{maxWidth:1300,margin:"0 auto",padding:16,boxSizing:"border-box"}}>
  <aside className="mb-4 space-y-2 rounded-xl border border-amber-300 bg-amber-50 p-4">
   <strong>LABORATOIRE R2.5 — DONNÉES FICTIVES</strong><p className="text-sm">Composants réels, transport simulé, aucun accès hébergé. Les événements externes ne sont pas des actions de l’enseignant.</p>
   <label className="block text-sm">Acteur de test<select className="block w-full rounded border bg-white p-2" value={actor} onChange={e=>setActor(e.target.value)}>{Object.entries(accounts).map(([key,a])=><option key={key} value={key}>{a.label}</option>)}</select></label>
   <label className="block text-sm">Scénario de recette<select className="block w-full rounded border bg-white p-2" value={scenario} onChange={e=>{resetTeacherFixture(e.target.value);setSimulation("");setScenario(e.target.value);}}>{Object.entries(labels).map(([key,label])=><option key={key} value={key}>{label}</option>)}</select></label>
   {actor==="teacher"&&<div className="flex flex-wrap gap-2"><button type="button" className="sn-btn-ghost" onClick={()=>external("confirm")}>Simuler la confirmation externe</button><button type="button" className="sn-btn-ghost" onClick={()=>external("return")}>Simuler le retour externe</button>{scenario==="stale"&&<button type="button" className="sn-btn-ghost" onClick={()=>external("concurrent")}>Simuler la modification concurrente</button>}</div>}
   {simulation&&<p role="status">{simulation}</p>}
  </aside>
  <FixtureAuth.Provider value={{user:accounts[actor],loading:false}}>
   <MemoryRouter key={actor+"|"+scenario} initialEntries={["/app/teacher/r25-pedagogical"]}>
    <Routes><Route path="/app/teacher/r25-pedagogical" element={<R25PublicationGate role="teacher" pedagogical/>}/><Route path="*" element={<p role="status">Accès au laboratoire refusé pour cet acteur.</p>}/></Routes>
   </MemoryRouter>
  </FixtureAuth.Provider>
 </div>;
}
createRoot(document.getElementById("root")).render(<Lab/>);
