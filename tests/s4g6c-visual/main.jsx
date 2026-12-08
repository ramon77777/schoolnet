import React,{useState} from "react";
import {createRoot} from "react-dom/client";
import {MemoryRouter} from "react-router-dom";
import HostedPublicationPilotPage from "@/features/official-documents/pages/HostedPublicationPilotPage";
import "@/index.css";
import {accounts,FixtureAuth} from "./fixtureAuth.jsx";
function Lab(){
 const [actor,setActor]=useState("approver");
 const user=accounts[actor];
 const viewerRole=user.role==="teacher"?"school_admin":user.role;
 return <div style={{maxWidth:1200,margin:"0 auto",padding:"16px",boxSizing:"border-box"}}>
  <div style={{background:"#fff7ed",border:"1px solid #fdba74",borderRadius:12,padding:12,marginBottom:16}}>
   <strong>LABORATOIRE VISUEL — DONNÉES FICTIVES</strong>
   <p style={{fontSize:13,margin:"6px 0"}}>Aucun compte réel, aucune connexion Supabase. Le transport est simulé. Rechargez la page pour recommencer.</p>
   <label style={{display:"block",fontSize:14,fontWeight:600}}>Acteur de test
    <select aria-label="Acteur de test" value={actor} onChange={e=>setActor(e.target.value)} style={{display:"block",maxWidth:"100%",background:"white",border:"1px solid #cbd5e1",borderRadius:8,padding:8,marginTop:6}}>
     {Object.entries(accounts).map(([key,a])=><option key={key} value={key}>{a.label}</option>)}
    </select>
   </label>
  </div>
  <FixtureAuth.Provider value={{user,loading:false}}><HostedPublicationPilotPage viewerRole={viewerRole}/></FixtureAuth.Provider>
 </div>
}
if(!import.meta.env.DEV||window.location.origin!=="http://127.0.0.1:5176")throw Error("VISUAL_LAB_LOOPBACK_ONLY");
createRoot(document.getElementById("root")).render(<MemoryRouter><Lab/></MemoryRouter>);
