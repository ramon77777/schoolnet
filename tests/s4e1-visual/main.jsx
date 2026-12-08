import React,{useMemo,useState} from "react";
import {createRoot} from "react-dom/client";
import SchoolTimetableWorkspace from "@/features/timetable/components/SchoolTimetableWorkspace";
import SchoolTimetableReaderWorkspace from "@/features/timetable/components/SchoolTimetableReaderWorkspace";
import {transport,reader} from "./fixture.js";
import "@/index.css";
function Lab(){
 const [mode,setMode]=useState("rooms");
 const [role,setRole]=useState("teacher");
 const rt=useMemo(()=>reader(role),[role]);
 return <div style={{maxWidth:1200,margin:"0 auto",padding:16}}><header style={{background:"#fff7ed",border:"1px solid #fdba74",borderRadius:12,padding:12,marginBottom:16}}><strong>LABORATOIRE VISUEL — DONNÉES FICTIVES</strong><p style={{fontSize:13,margin:"6px 0"}}>Aucun compte réel ni connexion Supabase. Recharger réinitialise les données.</p><div style={{display:"flex",flexWrap:"wrap",gap:8}}><button type="button" className="sn-btn-ghost" onClick={()=>setMode("rooms")}>Salles</button><button type="button" className="sn-btn-ghost" onClick={()=>setMode("timetable")}>Planning</button><button type="button" className="sn-btn-ghost" onClick={()=>setMode("reader")}>Consultation</button></div>{mode==="reader"&&<label style={{display:"block",marginTop:8}}>Acteur de consultation<select aria-label="Acteur de consultation" className="sn-input" value={role} onChange={e=>setRole(e.target.value)}><option value="teacher">Enseignant</option><option value="student">Apprenant</option><option value="parent">Parent</option></select></label>}</header>{mode==="reader"?<SchoolTimetableReaderWorkspace key={role} role={role} transport={rt}/>:<SchoolTimetableWorkspace key={mode} mode={mode} transport={transport}/>}</div>
}
if(!import.meta.env.DEV||window.location.origin!=="http://127.0.0.1:5177")throw Error("LOOPBACK_ONLY");
createRoot(document.getElementById("root")).render(<Lab/>);
