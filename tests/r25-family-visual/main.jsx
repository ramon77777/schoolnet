import React,{useState} from "react";
import {createRoot} from "react-dom/client";
import {MemoryRouter,Routes,Route} from "react-router-dom";
import R25PublicationGate from "@/features/official-documents/pages/R25PublicationGate";
import {SCHOOLNET_R25_RELEASED} from "@/features/official-documents/lib/r25PublicationRelease";
import "@/index.css";
import {FixtureAuth} from "./fixtureAuth.jsx";
import {accounts,scenarios,externalEvents,resetFamilyFixture,simulateFamilyExternal,familyAudit} from "./family-state.mjs";
if(!import.meta.env.DEV||location.origin!=="http://127.0.0.1:5180"||SCHOOLNET_R25_RELEASED!==false)throw Error("R25_VISUAL_LOOPBACK_ONLY");
Object.defineProperty(window,"__r25FamilyAudit",{value:familyAudit,writable:false,configurable:false});
const labels={lifecycle:"Republication R1 à R3",empty:"Aucune autorisation",expired:"Droits expirés",suspended:"Établissement suspendu","broken-link":"Lien familial révoqué",corrupt:"PDF corrompu","changed-proof":"Preuve modifiée",race:"Révocation pendant téléchargement","session-switch":"Changement de compte en cours","invalid-list":"Liste incohérente",limit:"Révision R50"};
const eventLabels={"withdraw-R1":"Retirer R1","publish-R2":"Publier R2 sans droit","grant-parent-R2":"Autoriser le parent R2","grant-student-R2":"Autoriser l’élève R2","revoke-parent-R2":"Révoquer le parent R2","break-link":"Rompre le lien familial","withdraw-R2":"Retirer R2","publish-R3":"Publier R3 sans droit","grant-parent-R3":"Autoriser le parent R3","grant-student-R3":"Autoriser l’élève R3","race-revoke":"Révoquer pendant le téléchargement",release:"Terminer la lecture simulée"};
function Lab(){
 const [actor,setActor]=useState("parent"),[scenario,setScenario]=useState("lifecycle"),[role,setRole]=useState("parent"),[event,setEvent]=useState(""),[notice,setNotice]=useState("");
 function external(){try{simulateFamilyExternal(event);setNotice("Événement fictif enregistré.");}catch{setNotice("Événement fictif refusé.");}}
 return <div style={{maxWidth:1300,margin:"0 auto",padding:16,boxSizing:"border-box"}}>
  <aside className="mb-4 space-y-2 rounded-xl border border-amber-300 bg-amber-50 p-4">
   <strong>LABORATOIRE R2.5 — DONNÉES FICTIVES</strong><p className="text-sm">Interfaces réelles, transport simulé. Les événements ci-dessous simulent des décisions d’autres acteurs, pas des droits des familles.</p>
   <label className="block text-sm">Acteur de test<select className="block w-full rounded border bg-white p-2" value={actor} onChange={e=>{const key=e.target.value;setActor(key);setRole(accounts[key].role==="student"?"student":"parent");}}>{Object.entries(accounts).map(([key,a])=><option key={key} value={key}>{a.label}</option>)}</select></label>
   <label className="block text-sm">Route de test<select className="block w-full rounded border bg-white p-2" value={role} onChange={e=>setRole(e.target.value)}><option value="parent">Parent</option><option value="student">Élève</option></select></label>
   <label className="block text-sm">Scénario de recette<select className="block w-full rounded border bg-white p-2" value={scenario} onChange={e=>{resetFamilyFixture(e.target.value);setEvent("");setNotice("");setScenario(e.target.value);}}>{scenarios.map(k=><option key={k} value={k}>{labels[k]}</option>)}</select></label>
   <label className="block text-sm">Événement externe de test<select className="block w-full rounded border bg-white p-2" value={event} onChange={e=>{setEvent(e.target.value);setNotice("");}}><option value="">—</option>{externalEvents.map(k=><option key={k} value={k}>{eventLabels[k]}</option>)}</select></label>
   <button type="button" className="sn-btn-ghost" disabled={!event} onClick={external}>Simuler l’événement externe</button>{notice&&<p role="status">{notice}</p>}
  </aside>
  <FixtureAuth.Provider value={{user:accounts[actor],loading:false}}>
   <MemoryRouter key={actor+"|"+role+"|"+scenario} initialEntries={["/app/"+role+"/r25-bulletins"]}>
    <Routes><Route path="/app/parent/r25-bulletins" element={<R25PublicationGate role="parent"/>}/><Route path="/app/student/r25-bulletins" element={<R25PublicationGate role="student"/>}/><Route path="*" element={<p role="status">Accès au laboratoire refusé pour cet acteur.</p>}/></Routes>
   </MemoryRouter>
  </FixtureAuth.Provider>
 </div>;
}
createRoot(document.getElementById("root")).render(<Lab/>);
