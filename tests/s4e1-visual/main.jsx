import React,{useState} from "react";
import {createRoot} from "react-dom/client";
import SchoolTimetableWorkspace from "@/features/timetable/components/SchoolTimetableWorkspace";
import {transport} from "./fixture.js";
import "@/index.css";
function Lab(){
 const [mode,setMode]=useState("rooms");
 return <div style={{maxWidth:1200,margin:"0 auto",padding:16}}><header style={{background:"#fff7ed",border:"1px solid #fdba74",borderRadius:12,padding:12,marginBottom:16}}><strong>LABORATOIRE VISUEL — DONNÉES FICTIVES</strong><p style={{fontSize:13,margin:"6px 0"}}>Aucun compte réel ni connexion Supabase. Recharger réinitialise les données.</p><div style={{display:"flex",flexWrap:"wrap",gap:8}}><button type="button" className="sn-btn-ghost" onClick={()=>setMode("rooms")}>Salles</button><button type="button" className="sn-btn-ghost" onClick={()=>setMode("timetable")}>Planning</button></div></header><SchoolTimetableWorkspace key={mode} mode={mode} transport={transport}/></div>
}
if(!import.meta.env.DEV||window.location.origin!=="http://127.0.0.1:5177")throw Error("LOOPBACK_ONLY");
createRoot(document.getElementById("root")).render(<Lab/>);
