import {useCallback,useEffect,useRef,useState,type FormEvent,type ReactNode} from "react";
import TimetableWeeklyView from "../components/TimetableWeeklyView";
import {TIMETABLE_WEEK_DAYS,type TimetableDayOfWeek} from "../types/timetable.types";
import {timetableError,type SchoolTimetableTransport,type School,type Year,type Room,type RoomDraft,type RoomCommand,type Slot,type SlotDraft,type SlotCommand,type Plan} from "../lib/schoolTimetableModel";

const input="sn-input min-w-0";
const primary="sn-btn-primary disabled:cursor-not-allowed disabled:opacity-50";
const ghost="sn-btn-ghost disabled:cursor-not-allowed disabled:opacity-50";
const label="block text-sm font-semibold text-slate-700 space-y-1";
const card="sn-card p-4 md:p-6";
const blank=(s:string)=>s.trim()||null;
const fmt=(s:string)=>s.slice(0,5);
const sortName=<T extends {name:string}>(rows:T[])=>[...rows].sort((a,b)=>a.name.localeCompare(b.name,"fr"));
type Mode="rooms"|"timetable";

function useData<T>(load:(signal:AbortSignal)=>Promise<T>){
 const [data,setData]=useState<T|null>(null);
 const [error,setError]=useState("");
 const [notice,setNotice]=useState("");
 const [busy,setBusy]=useState(false);
 const ref=useRef<AbortController|null>(null);
 const locked=useRef(false);
 useEffect(()=>{
  const c=new AbortController();ref.current=c;
  void load(c.signal).then(v=>{if(!c.signal.aborted)setData(v)}).catch(e=>{if(!c.signal.aborted)setError(timetableError(e))});
  return ()=>{c.abort();ref.current=null};
 },[load]);
 async function refresh(){
  const c=ref.current;if(!c||c.signal.aborted||locked.current)return;
  locked.current=true;setBusy(true);setData(null);setError("");setNotice("");
  try{const v=await load(c.signal);if(!c.signal.aborted)setData(v)}catch(e){if(!c.signal.aborted)setError(timetableError(e))}
  finally{locked.current=false;if(!c.signal.aborted)setBusy(false)}
 }
 async function write(task:(signal:AbortSignal)=>Promise<void>){
  const c=ref.current;if(!c||c.signal.aborted||locked.current||!data)return;
  locked.current=true;setBusy(true);setError("");setNotice("");
  let message="";
  try{await task(c.signal);message="Opération enregistrée."}catch(e){if(!c.signal.aborted)setError(timetableError(e))}
  // Always re-read after a write, including a lost or rejected response. Never replay.
  if(!c.signal.aborted){
   try{const v=await load(c.signal);if(!c.signal.aborted){setData(v);if(message)setNotice(message)}}
   catch(e){if(!c.signal.aborted){setData(null);setError(timetableError(e));if(message)setNotice("Opération confirmée, mais actualisation impossible.")}}
  }
  locked.current=false;if(!c.signal.aborted)setBusy(false);
 }
 return {data,error,notice,busy,refresh,write};
}
function Feedback({error,notice,busy}:{error:string;notice:string;busy:boolean}){
 return <>{busy&&<p role="status" className="text-sm text-slate-600">Traitement en cours…</p>}{error&&<p role="alert" className="rounded-xl bg-red-50 p-3 text-sm text-red-800 break-words">{error}</p>}{notice&&<p role="status" className="rounded-xl bg-emerald-50 p-3 text-sm text-emerald-800">{notice}</p>}</>;
}
function Stat({name,value}:{name:string;value:number}){
 return <div className="sn-card p-4 min-w-0"><p className="text-xs font-semibold uppercase tracking-wide text-slate-500">{name}</p><p className="mt-1 text-2xl font-extrabold text-slate-900">{value}</p></div>
}
function Status({active,stale=false}:{active:boolean;stale?:boolean}){
 return <span className={"rounded-full px-2.5 py-1 text-xs font-semibold "+(!active?"bg-slate-100 text-slate-700":stale?"bg-amber-100 text-amber-900":"bg-emerald-50 text-emerald-800")}>{!active?"Inactif":stale?"À régulariser":"Actif"}</span>
}
function Confirmation({title,description,busy,onCancel,onConfirm}:{title:string;description:string;busy:boolean;onCancel:()=>void;onConfirm:()=>void}){
 return <section aria-label="Confirmation" className="rounded-2xl border border-amber-200 bg-amber-50 p-4 space-y-3"><h3 className="font-bold text-slate-900">{title}</h3><p className="text-sm text-slate-700">{description}</p><div className="flex flex-wrap gap-2"><button type="button" className={ghost} onClick={onCancel} disabled={busy}>Annuler</button><button type="button" className={primary} onClick={onConfirm} disabled={busy}>Confirmer</button></div></section>
}
function RoomForm({room,busy,onCancel,onSave}:{room:Room|null;busy:boolean;onCancel:()=>void;onSave:(d:RoomDraft)=>void}){
 const [name,setName]=useState(room?.name??"");
 const [capacity,setCapacity]=useState(room?.capacity?.toString()??"");
 const [notes,setNotes]=useState(room?.notes??"");
 const [error,setError]=useState("");
 function submit(e:FormEvent){
  e.preventDefault();const cap=capacity.trim()===""?null:Number(capacity);
  if(!name.trim()||name.trim().length>120||(cap!==null&&(!Number.isInteger(cap)||cap<=0||cap>2147483647))||notes.trim().length>1000){setError("Vérifiez le nom, la capacité et les observations.");return}
  onSave({name:name.trim(),capacity:cap,notes:blank(notes)});
 }
 return <form onSubmit={submit} className={card+" space-y-4"} aria-label={room?"Modifier une salle":"Nouvelle salle"}>
  <h2 className="text-lg font-bold">{room?"Modifier la salle":"Nouvelle salle"}</h2>
  <p className="text-sm text-slate-500">{room?room.code:"Le code SAL- est généré automatiquement."}</p>
  <fieldset disabled={busy} className="min-w-0 grid gap-3 sm:grid-cols-2">
   <label className={label}>Nom de la salle<input className={input} required maxLength={120} value={name} onChange={e=>setName(e.target.value)}/></label>
   <label className={label}>Capacité (facultative)<input className={input} type="number" min={1} max={2147483647} step={1} value={capacity} onChange={e=>setCapacity(e.target.value)}/></label>
   <label className={label+" sm:col-span-2"}>Observations<textarea className={input} rows={2} maxLength={1000} value={notes} onChange={e=>setNotes(e.target.value)}/></label>
  </fieldset>
  {error&&<p role="alert" className="text-sm text-red-700">{error}</p>}
  <div className="flex flex-wrap gap-2"><button type="button" className={ghost} disabled={busy} onClick={onCancel}>Annuler</button><button className={primary} disabled={busy}>Enregistrer la salle</button></div>
 </form>
}
function RoomsPanel({school,transport}:{school:School;transport:SchoolTimetableTransport}){
 const load=useCallback((signal:AbortSignal)=>transport.rooms(school.id,signal),[school.id,transport]);
 const state=useData(load);
 const [query,setQuery]=useState("");
 const [filter,setFilter]=useState("all");
 const [editor,setEditor]=useState<Room|null|undefined>(undefined);
 const [confirm,setConfirm]=useState<Room|null>(null);
 const rooms=state.data??[];
 const shown=sortName(rooms).filter(r=>(filter==="all"||(filter==="active")===r.isActive)&&[r.name,r.code].some(v=>v.toLocaleLowerCase("fr").includes(query.trim().toLocaleLowerCase("fr"))));
 const apply=(c:RoomCommand)=>{setEditor(undefined);setConfirm(null);void state.write(signal=>transport.writeRoom(school.id,c,signal))};
 return <div className="space-y-4">
  <Feedback {...state}/>
  {!state.data&&!state.error&&<p role="status" className={card}>Chargement des salles…</p>}
  <div className="flex flex-wrap gap-2"><button className={ghost} disabled={state.busy} onClick={()=>{setEditor(undefined);setConfirm(null);void state.refresh()}}>Actualiser</button><button className={primary} disabled={!state.data||state.busy} onClick={()=>{setConfirm(null);setEditor(null)}}>+ Nouvelle salle</button></div>
  {state.data&&<>
   <div className="grid grid-cols-2 gap-3 sm:grid-cols-3"><Stat name="Salles" value={rooms.length}/><Stat name="Actives" value={rooms.filter(r=>r.isActive).length}/><Stat name="Inactives" value={rooms.filter(r=>!r.isActive).length}/></div>
   {editor!==undefined&&<RoomForm key={editor?editor.id+":"+editor.version:"new"} room={editor} busy={state.busy} onCancel={()=>setEditor(undefined)} onSave={draft=>apply(editor?{action:"update",room:editor,draft}:{action:"create",draft})}/>}
   {confirm&&<Confirmation title={confirm.isActive?"Désactiver la salle ?":"Réactiver la salle ?"} description={confirm.name+" — son code et son historique seront conservés."} busy={state.busy} onCancel={()=>setConfirm(null)} onConfirm={()=>apply({action:"set_active",room:confirm,active:!confirm.isActive})}/>}
   <section className={card+" space-y-4"}><h2 className="font-bold text-lg">Catalogue des salles</h2>
    <div className="grid gap-3 sm:grid-cols-2"><label className={label}>Rechercher une salle<input className={input} value={query} onChange={e=>setQuery(e.target.value)} placeholder="Nom ou code"/></label><label className={label}>Statut<select aria-label="Statut" className={input} value={filter} onChange={e=>setFilter(e.target.value)}><option value="all">Toutes</option><option value="active">Actives</option><option value="inactive">Inactives</option></select></label></div>
    {!shown.length?<p className="rounded-xl bg-slate-50 p-5 text-sm text-slate-600">{rooms.length?"Aucune salle ne correspond aux filtres.":"Aucune salle enregistrée."}</p>:<div className="grid gap-3 md:grid-cols-2">{shown.map(r=><article key={r.id} className="rounded-xl border border-slate-200 p-4 min-w-0 space-y-3">
     <div className="flex flex-wrap items-start justify-between gap-2"><div className="min-w-0"><p className="text-xs font-semibold text-blue-700">{r.code}</p><h3 className="mt-1 font-bold text-slate-900 break-words">{r.name}</h3></div><Status active={r.isActive}/></div>
     <p className="text-sm text-slate-600">{r.capacity===null?"Capacité non renseignée":r.capacity+" places"}</p>
     {r.notes&&<p className="text-sm text-slate-600 break-words">{r.notes}</p>}
     <div className="flex flex-wrap gap-2"><button className={ghost} disabled={state.busy} onClick={()=>{setConfirm(null);setEditor(r)}}>Modifier</button><button className={ghost} disabled={state.busy} onClick={()=>{setEditor(undefined);setConfirm(r)}}>{r.isActive?"Désactiver":"Réactiver"}</button></div>
    </article>)}</div>}
   </section>
  </>}
 </div>
}
function SlotForm({slot,plan,busy,onCancel,onSave}:{slot:Slot|null;plan:Plan;busy:boolean;onCancel:()=>void;onSave:(d:SlotDraft)=>void}){
 const [classId,setClassId]=useState(slot?.classId??"");
 const [linkId,setLinkId]=useState(slot?.linkId??"");
 const [roomId,setRoomId]=useState(slot?.roomId??"");
 const [day,setDay]=useState<TimetableDayOfWeek>(slot?.day??1);
 const [start,setStart]=useState(slot?fmt(slot.startsAt):"08:00");
 const [end,setEnd]=useState(slot?fmt(slot.endsAt):"10:00");
 const [notes,setNotes]=useState(slot?.notes??"");
 const [error,setError]=useState("");
 const options=plan.options.filter(o=>o.classId===classId);
 const course=options.find(o=>o.linkId===linkId);
 const classes=[...new Map(plan.options.map(o=>[o.classId,o.className])).entries()].sort((a,b)=>a[1].localeCompare(b[1],"fr"));
 function submit(e:FormEvent){
  e.preventDefault();if(!course||!start||!end||start>=end||(roomId&&!plan.rooms.some(r=>r.id===roomId&&r.isActive))){setError("Sélectionnez un cours officiel, une salle disponible et des horaires valides.");return}
  onSave({linkId,roomId:roomId||null,day,startsAt:start,endsAt:end,notes:blank(notes)});
 }
 return <form aria-label={slot?"Modifier un créneau":"Nouveau créneau"} onSubmit={submit} className={card+" space-y-4"}>
  <h2 className="text-lg font-bold">{slot?"Modifier le créneau":"Nouveau créneau"}</h2>
  <fieldset disabled={busy} className="min-w-0 grid gap-3 sm:grid-cols-2">
   <label className={label}>Classe<select aria-label="Classe" className={input} required value={classId} onChange={e=>{setClassId(e.target.value);setLinkId("")}}><option value="">Choisir une classe</option>{classes.map(([id,name])=><option key={id} value={id}>{name}</option>)}</select></label>
   <label className={label}>Cours officiel<select aria-label="Cours officiel" className={input} required value={linkId} onChange={e=>setLinkId(e.target.value)}><option value="">Choisir un cours</option>{options.map(o=><option key={o.linkId} value={o.linkId}>{o.courseTitle} — {o.teacherName}</option>)}</select></label>
   <div className="rounded-xl bg-blue-50 p-3 text-sm sm:col-span-2 break-words"><p className="text-xs text-blue-800 font-semibold">ENSEIGNANT AFFECTÉ AUTOMATIQUEMENT</p><p className="font-bold text-slate-900 mt-1">{course?.teacherName??"Sélectionnez un cours officiel"}</p>{course&&<p className="text-slate-600">{course.subjectName}</p>}</div>
   <label className={label}>Salle (facultative)<select aria-label="Salle (facultative)" className={input} value={roomId} onChange={e=>setRoomId(e.target.value)}><option value="">Sans salle</option>{sortName(plan.rooms.filter(r=>r.isActive)).map(r=><option key={r.id} value={r.id}>{r.name} — {r.code}</option>)}</select></label>
   <label className={label}>Jour<select aria-label="Jour" className={input} value={day} onChange={e=>setDay(Number(e.target.value) as TimetableDayOfWeek)}>{TIMETABLE_WEEK_DAYS.map(d=><option key={d.value} value={d.value}>{d.label}</option>)}</select></label>
   <label className={label}>Heure de début<input className={input} type="time" required value={start} onChange={e=>setStart(e.target.value)}/></label>
   <label className={label}>Heure de fin<input className={input} type="time" required value={end} onChange={e=>setEnd(e.target.value)}/></label>
   <label className={label+" sm:col-span-2"}>Observations internes<textarea className={input} maxLength={1000} rows={2} value={notes} onChange={e=>setNotes(e.target.value)}/></label>
  </fieldset>
  {error&&<p role="alert" className="text-sm text-red-700">{error}</p>}
  <div className="flex flex-wrap gap-2"><button type="button" className={ghost} disabled={busy} onClick={onCancel}>Annuler</button><button className={primary} disabled={busy||!course}>Enregistrer le créneau</button></div>
 </form>
}
function SlotsPanel({school,year,transport}:{school:School;year:Year;transport:SchoolTimetableTransport}){
 const load=useCallback((signal:AbortSignal)=>transport.plan(school.id,year.id,signal),[school.id,year.id,transport]);
 const state=useData(load);
 const [classFilter,setClass]=useState("");
 const [teacherFilter,setTeacher]=useState("");
 const [roomFilter,setRoom]=useState("");
 const [status,setStatus]=useState("active");
 const [editor,setEditor]=useState<Slot|null|undefined>(undefined);
 const [confirm,setConfirm]=useState<Slot|null>(null);
 const plan=state.data;
 const slots=plan?.slots??[];
 const opts=plan?.options??[];
 const classes=[...new Map([...slots,...opts].map(s=>[s.classId,s.className])).entries()].sort((a,b)=>a[1].localeCompare(b[1],"fr"));
 const teachers=[...new Map([...slots,...opts].map(s=>[s.teacherId,s.teacherName])).entries()].sort((a,b)=>a[1].localeCompare(b[1],"fr"));
 const visible=slots.filter(s=>(!classFilter||s.classId===classFilter)&&(!teacherFilter||s.teacherId===teacherFilter)&&(!roomFilter||(roomFilter==="none"?s.roomId===null:s.roomId===roomFilter))&&(status==="all"||status==="active"&&s.isActive||status==="inactive"&&!s.isActive||status==="stale"&&s.isActive&&!s.sourceAvailable));
 const weekly=visible.map(s=>({...s,dayOfWeek:s.day,schoolYearName:year.name,roomCode:plan?.rooms.find(r=>r.id===s.roomId)?.code??null}));
 const apply=(c:SlotCommand)=>{setEditor(undefined);setConfirm(null);void state.write(signal=>transport.writeSlot(school.id,year.id,c,signal))};
 const filterSelect=(name:string,value:string,set:(v:string)=>void,items:ReactNode)=><label className={label}>{name}<select aria-label={name} className={input} value={value} onChange={e=>set(e.target.value)}><option value="">Tous</option>{items}</select></label>;
 return <div className="space-y-4">
  <Feedback {...state}/>
  {!plan&&!state.error&&<p role="status" className={card}>Chargement de l’emploi du temps…</p>}
  <div className="flex flex-wrap gap-2"><button className={ghost} disabled={state.busy} onClick={()=>{setEditor(undefined);setConfirm(null);void state.refresh()}}>Actualiser</button><button className={primary} disabled={!plan||!year.isCurrent||!opts.length||state.busy} onClick={()=>{setConfirm(null);setEditor(null)}}>+ Nouveau créneau</button></div>
  {!year.isCurrent&&<p className="rounded-xl bg-amber-50 p-3 text-sm text-amber-900">Année archivée : consultation et libération de réservations uniquement.</p>}
  {plan&&<>
   <div className="grid grid-cols-2 gap-3 sm:grid-cols-3"><Stat name="Créneaux actifs" value={slots.filter(s=>s.isActive).length}/><Stat name="Cours planifiables" value={opts.length}/><Stat name="À régulariser" value={slots.filter(s=>s.isActive&&!s.sourceAvailable).length}/></div>
   {slots.some(s=>s.isActive&&!s.sourceAvailable)&&<p className="rounded-xl bg-amber-50 p-3 text-sm text-amber-900">Un créneau à régulariser n’est plus visible par les familles ou les enseignants. Désactivez-le puis réactivez-le explicitement après vérification des sources et des disponibilités.</p>}
   {!opts.length&&year.isCurrent&&<p className="rounded-xl bg-amber-50 p-3 text-sm text-amber-900">Aucun cours officiel actif à planifier. Vérifiez les affectations et les rattachements.</p>}
   {editor!==undefined&&<SlotForm key={editor?editor.id+":"+editor.version:"new"} slot={editor} plan={plan} busy={state.busy} onCancel={()=>setEditor(undefined)} onSave={draft=>apply(editor?{action:"update",slot:editor,draft}:{action:"create",draft})}/>}
   {confirm&&<Confirmation title={confirm.isActive?"Désactiver le créneau ?":"Réactiver le créneau ?"} description={confirm.courseTitle+" — "+fmt(confirm.startsAt)+" à "+fmt(confirm.endsAt)+". L'historique est conservé."} busy={state.busy} onCancel={()=>setConfirm(null)} onConfirm={()=>apply({action:"set_active",slot:confirm,active:!confirm.isActive})}/>}
   <section className={card+" space-y-3"}><h2 className="text-lg font-bold">Filtres du planning</h2><div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
    {filterSelect("Classe du planning",classFilter,setClass,classes.map(([id,name])=><option key={id} value={id}>{name}</option>))}
    {filterSelect("Enseignant",teacherFilter,setTeacher,teachers.map(([id,name])=><option key={id} value={id}>{name}</option>))}
    {filterSelect("Salle du planning",roomFilter,setRoom,<><option value="none">Sans salle</option>{sortName(plan.rooms).map(r=><option key={r.id} value={r.id}>{r.name}</option>)}</>)}
    <label className={label}>État du créneau<select aria-label="État du créneau" className={input} value={status} onChange={e=>setStatus(e.target.value)}><option value="active">Actifs</option><option value="all">Tous</option><option value="inactive">Inactifs</option><option value="stale">À régulariser</option></select></label>
   </div></section>
   <TimetableWeeklyView slots={weekly} emptyTitle="Aucun créneau correspondant" emptyDescription="Modifiez les filtres ou ajoutez un cours officiel à planifier." renderSlotActions={s=><><Status active={s.isActive} stale={!s.sourceAvailable}/><button className={ghost} disabled={state.busy||!year.isCurrent||!s.sourceAvailable} onClick={()=>{setConfirm(null);setEditor(s)}}>Modifier</button><button className={ghost} disabled={state.busy||(!s.isActive&&(!year.isCurrent||!s.sourceAvailable))} onClick={()=>{setEditor(undefined);setConfirm(s)}}>{s.isActive?"Désactiver":"Réactiver"}</button></>}/>
  </>}
 </div>
}
function YearPanel({school,transport}:{school:School;transport:SchoolTimetableTransport}){
 const load=useCallback((signal:AbortSignal)=>transport.years(school.id,signal),[school.id,transport]);
 const state=useData(load);
 const [chosen,setChosen]=useState("");
 const years=state.data??[];
 const current=years.filter(y=>y.isCurrent);
 const year=years.find(y=>y.id===chosen)??(current.length===1?current[0]:null);
 return <div className="space-y-4"><Feedback {...state}/>{!state.data&&!state.error&&<p role="status">Chargement des années scolaires…</p>}
  {state.error&&<button className={ghost} onClick={()=>void state.refresh()}>Actualiser les années</button>}
  {state.data&&<section className={card}><label className={label}>Année scolaire<select aria-label="Année scolaire" className={input+" max-w-lg"} value={year?.id??""} onChange={e=>setChosen(e.target.value)}><option value="">Choisir une année</option>{years.map(y=><option key={y.id} value={y.id}>{y.name}{y.isCurrent?" — courante":""}</option>)}</select></label>{current.length!==1&&<p role="alert" className="mt-2 text-sm text-amber-800">Année courante non déterminée. Les nouvelles réservations sont bloquées.</p>}</section>}
  {year&&<SlotsPanel key={school.id+"|"+year.id+"|"+String(current.length===1&&year.isCurrent)} school={school} year={{...year,isCurrent:current.length===1&&year.isCurrent}} transport={transport}/>}
 </div>
}
export default function SchoolTimetableWorkspace({mode,transport}:{mode:Mode;transport:SchoolTimetableTransport}){
 const load=useCallback((signal:AbortSignal)=>transport.schools(signal),[transport]);
 const state=useData(load);
 const [chosen,setChosen]=useState("");
 const schools=state.data??[];
 const school=schools.find(s=>s.id===chosen)??schools[0];
 return <main className="space-y-5 pb-10 min-w-0">
  <header className="sn-card bg-gradient-to-r from-white via-blue-50 to-indigo-100 p-5 md:p-7"><p className="text-xs font-extrabold uppercase tracking-widest text-indigo-700">SCHOOLNET · Exploitation scolaire</p><h1 className="mt-2 text-2xl font-extrabold tracking-tight text-slate-950 md:text-3xl">{mode==="rooms"?"Gestion des salles":"Emplois du temps"}</h1><p className="mt-2 text-sm leading-6 text-slate-600">{mode==="rooms"?"Organisez les espaces de cours de votre établissement. Les codes sont attribués automatiquement.":"Planifiez les cours officiels selon les affectations et les disponibilités de votre établissement."}</p></header>
  <Feedback {...state}/>
  {!state.data&&!state.error&&<p role="status">Vérification des établissements autorisés…</p>}
  {state.error&&<button className={ghost} onClick={()=>void state.refresh()}>Actualiser les établissements</button>}
  {state.data&&!school&&<p className={card}>Aucun établissement autorisé.</p>}
  {school&&<section className={card}><label className={label}>Établissement autorisé<select aria-label="Établissement autorisé" className={input+" max-w-lg"} value={school.id} onChange={e=>setChosen(e.target.value)}>{schools.map(s=><option key={s.id} value={s.id}>{s.name} — {s.code}</option>)}</select></label></section>}
  {school&&(mode==="rooms"?<RoomsPanel key={school.id} school={school} transport={transport}/>:<YearPanel key={school.id} school={school} transport={transport}/>)}
 </main>
}
