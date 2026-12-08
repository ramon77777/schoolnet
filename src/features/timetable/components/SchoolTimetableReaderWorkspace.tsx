import {useEffect,useState} from "react";
import TimetableWeeklyView from "./TimetableWeeklyView";
import type {Child,ReaderRole,ReaderSlot,ReaderTransport} from "../lib/schoolTimetableReaderModel";
import {timetableError} from "../lib/schoolTimetableModel";
const card="sn-card p-4 md:p-6";
function ReaderPlan({transport,childId}:{transport:ReaderTransport;childId:string|null}){
 const [result,setResult]=useState<{rows:ReaderSlot[];error:string}|null>(null);
 useEffect(()=>{
  const c=new AbortController();
  void transport.slots(childId,c.signal).then(rows=>{if(!c.signal.aborted)setResult({rows,error:""})}).catch(e=>{if(!c.signal.aborted)setResult({rows:[],error:timetableError(e)})});
  return ()=>c.abort();
 },[transport,childId]);
 const [school,setSchool]=useState("");
 if(!result)return <p role="status" className={card}>Chargement de l’emploi du temps scolaire…</p>;
 if(result.error)return <p role="alert" className={card+" text-red-800"}>{result.error}</p>;
 const schools=[...new Map(result.rows.map(s=>[s.schoolId,s.schoolName])).entries()];
 const rows=result.rows.filter(s=>!school||s.schoolId===school);
 return <div className="space-y-4">
  <div className="grid grid-cols-2 gap-3 sm:grid-cols-3">{[{label:"Créneaux",value:rows.length},{label:"Cours",value:new Set(rows.map(s=>s.courseId)).size},{label:"Jours",value:new Set(rows.map(s=>s.dayOfWeek)).size}].map(s=><div className="sn-card p-4" key={s.label}><p className="text-xs font-semibold uppercase text-slate-500">{s.label}</p><p className="mt-1 text-2xl font-extrabold">{s.value}</p></div>)}</div>
  {schools.length>1&&<label className={card+" block text-sm font-semibold"}>Établissement du planning<select aria-label="Établissement du planning" className="sn-input mt-2" value={school} onChange={e=>setSchool(e.target.value)}><option value="">Tous</option>{schools.map(([id,name])=><option key={id} value={id}>{name}</option>)}</select></label>}
  <TimetableWeeklyView slots={rows} emptyTitle="Aucun créneau scolaire disponible" emptyDescription="Aucun cours scolaire actif et autorisé ne correspond actuellement à votre situation."/>
 </div>;
}
function Context({role,transport}:{role:ReaderRole;transport:ReaderTransport}){
 const [result,setResult]=useState<{children:Child[];error:string}|null>(null);
 const [chosen,setChosen]=useState("");
 useEffect(()=>{
  const c=new AbortController();
  void transport.context(c.signal).then(v=>{if(!c.signal.aborted)setResult({...v,error:""})}).catch(e=>{if(!c.signal.aborted)setResult({children:[],error:timetableError(e)})});
  return ()=>c.abort();
 },[transport]);
 if(!result)return <p role="status" className={card}>Vérification des accès scolaires…</p>;
 if(result.error)return <p role="alert" className={card+" text-red-800"}>{result.error}</p>;
 if(role!=="parent")return <ReaderPlan transport={transport} childId={null}/>;
 const child=result.children.find(c=>c.id===chosen)??result.children[0];
 if(!child)return <p className={card}>Aucun enfant scolaire actuellement autorisé.</p>;
 return <div className="space-y-4"><section className={card+" space-y-2"}><label className="block text-sm font-semibold">Enfant autorisé<select aria-label="Enfant autorisé" className="sn-input mt-2" value={child.id} onChange={e=>setChosen(e.target.value)}>{result.children.map(c=><option key={c.id} value={c.id}>{c.name} — {c.schoolName} / {c.className}</option>)}</select></label><p className="text-sm text-slate-600 break-words">{child.schoolName} · {child.className} · {child.yearName}</p></section><ReaderPlan key={child.id} transport={transport} childId={child.id}/></div>;
}
export default function SchoolTimetableReaderWorkspace({role,transport}:{role:ReaderRole;transport:ReaderTransport}){
 const [revision,setRevision]=useState(0);
 // Unmount all context and slot data on refresh, avoiding stale data on failure.
 return <main className="space-y-5 pb-8 min-w-0"><header className="sn-card bg-gradient-to-r from-white via-blue-50 to-indigo-100 p-5 md:p-7"><p className="text-xs font-extrabold uppercase tracking-widest text-indigo-700">SCHOOLNET · Exploitation scolaire</p><div className="mt-2 flex flex-wrap justify-between gap-3"><div><h1 className="text-2xl font-extrabold text-slate-950 md:text-3xl">{role==="teacher"?"Mes cours scolaires":role==="student"?"Mon emploi du temps scolaire":"Emplois du temps de mes enfants"}</h1><p className="mt-2 text-sm text-slate-600">Année courante · Créneaux officiels actifs · Consultation uniquement</p></div><button className="sn-btn-ghost" onClick={()=>setRevision(n=>n+1)}>Actualiser</button></div></header><Context key={revision} role={role} transport={transport}/></main>;
}
