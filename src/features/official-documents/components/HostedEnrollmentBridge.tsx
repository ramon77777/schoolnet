import {useEffect,useRef,useState} from "react";
import {type DraftScope} from "../lib/pedagogicalBulletinDraftModel";
import {admissionLabels,isAdmission,validEnrollmentInput,type EnrollmentRead} from "../lib/hostedEnrollmentBridgeModel";
import {readEnrollmentBridge,createEnrollmentBridge} from "../lib/hostedEnrollmentBridgeApi";
const blockers:Record<NonNullable<EnrollmentRead["blocker"]>,string>={
 year_alignment_required:"Année scolaire non régularisée. Le registre historique doit être rapproché avant toute nouvelle inscription.",
 rollover_not_installed:"Le contrôle de passage d’année n’est pas installé. La génération est suspendue.",
 existing_enrollment_conflict:"Un dossier d’inscription existe mais ne correspond pas à l’affectation active. Rapprochement administratif nécessaire.",
 identity_required:"Enregistrez d’abord une fiche administrative contrôlée."
};
export default function HostedEnrollmentBridge({scope,studentId,onCreated}:{scope:DraftScope;studentId:string;onCreated:()=>void}){
 const [data,setData]=useState<EnrollmentRead|null>(null),[revision,setRevision]=useState(0),[day,setDay]=useState(""),[type,setType]=useState(""),[busy,setBusy]=useState(false),[error,setError]=useState("");
 const active=useRef(true),running=useRef(false);
 const {schoolId,schoolYearId,classId,periodId}=scope;
 useEffect(()=>{active.current=true;return()=>{active.current=false;};},[]);
 useEffect(()=>{let live=true;void readEnrollmentBridge({schoolId,schoolYearId,classId,periodId},studentId).then(v=>{if(live){setData(v);setError("");}}).catch(()=>{if(live){setData(null);setError("Registre indisponible ou module non installé.");}});return()=>{live=false;};},[schoolId,schoolYearId,classId,periodId,studentId,revision]);
 const valid=!!data&&validEnrollmentInput(data,day,type);
 async function create(){
  if(running.current||!data||!valid||!isAdmission(type)||!window.confirm("Confirmer l’inscription administrative réelle de cet élève ? Le registre existant générera son numéro. Les bulletins historiques resteront inchangés."))return;
  running.current=true;setBusy(true);setError("");
  try{await createEnrollmentBridge(scope,studentId,data,day,type);if(active.current)onCreated();}
  catch{if(active.current){setData(null);setError("Inscription non confirmée. Actualisez le registre avant toute nouvelle tentative.");}}
  finally{running.current=false;if(active.current)setBusy(false);}
 }
 return <section className="rounded-lg border border-indigo-100 bg-white p-3 space-y-2"><header className="flex flex-wrap justify-between gap-2"><div><h5 className="font-semibold">Inscription administrative</h5><p className="text-xs text-slate-600">Numéro attribué par le registre SCHOOLNET, jamais saisi à la main.</p></div><button type="button" className="sn-btn-ghost" disabled={busy} onClick={()=>{setData(null);setError("");setRevision(n=>n+1);}}>Actualiser</button></header>
 {error?<p role="alert" className="text-sm text-red-700">{error}</p>:!data?<p role="status" className="text-sm">Contrôle du registre…</p>:<>
 {data.state==="registered"&&<div className="rounded bg-emerald-50 p-2 text-sm"><strong>{data.enrollmentNumber}</strong><p>Inscrit le {data.enrolledOn} · {data.admissionType&&admissionLabels[data.admissionType]}</p></div>}
 {data.blocker&&<p className="text-sm text-amber-800">{blockers[data.blocker]}</p>}
 {data.canCreate&&<><p className="text-sm">Aucune inscription enregistrée pour cette année. Confirmez les informations réelles une seule fois.</p><div className="grid sm:grid-cols-2 gap-2"><label className="text-sm">Date effective d’inscription<input className="sn-input w-full" type="date" min={data.yearStart} max={data.today<data.yearEnd?data.today:data.yearEnd} value={day} disabled={busy} onChange={e=>setDay(e.target.value)}/></label><label className="text-sm">Type d’admission<select className="sn-input w-full" disabled={busy} value={type} onChange={e=>setType(e.target.value)}><option value="">Choisir</option>{Object.entries(admissionLabels).map(([k,label])=><option key={k} value={k}>{label}</option>)}</select></label></div><button type="button" className="sn-btn-primary" disabled={busy||!valid} onClick={()=>void create()}>{busy?"Enregistrement…":"Enregistrer et générer le numéro"}</button></>}
 <p className="text-xs text-slate-600">Le matricule national est distinct. Aucun dossier existant, bulletin figé ou lien de classe n’est modifié.</p>
 </>}
 </section>;
}
