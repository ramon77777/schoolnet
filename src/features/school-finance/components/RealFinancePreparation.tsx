import {useEffect,useState} from "react";
import {getAdminSchools,type SchoolRecord} from "@/features/schools/lib/schoolManagementApi";
import {getLocalSchoolClassCatalog,getLocalSchoolClasses,type SchoolClassCatalog,type LocalSchoolClass} from "@/features/schools/lib/schoolClassesApi";
import {preparationLevels,preparationYear} from "../lib/financePreparationModel";
import {realScopeClosed} from "../lib/financeMode";

const field="w-full min-w-0 rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm mt-1 disabled:bg-slate-50 disabled:text-slate-500";
type SchoolData={catalog:SchoolClassCatalog;classes:LocalSchoolClass[]};

// This is intentionally independent of the financial scope and its commands.
// Selecting a school here never grants access to a financial registry.
export default function RealFinancePreparation({showLevel=false}:{showLevel?:boolean}){
 const [schools,setSchools]=useState<SchoolRecord[]|null>(null);
 const [school,setSchool]=useState("");
 const [data,setData]=useState<SchoolData|null>(null);
 const [year,setYear]=useState("");
 const [level,setLevel]=useState("");
 const [schoolError,setSchoolError]=useState("");
 const [catalogError,setCatalogError]=useState("");
 useEffect(()=>{
  let cancelled=false;
  getAdminSchools().then(rows=>{
   if(cancelled)return;
   const active=rows.filter(s=>s.status==="active");
   setSchools(active);
   setSchool(active[0]?.id??"");
  }).catch(()=>{if(!cancelled)setSchoolError("Impossible de charger les établissements. Cliquez sur Actualiser.");});
  return()=>{cancelled=true;};
 },[]);
 useEffect(()=>{
  if(!school)return;
  let cancelled=false;
  // Both existing readers enforce the local school perimeter server-side.
  Promise.all([getLocalSchoolClassCatalog(school),showLevel?getLocalSchoolClasses(school):Promise.resolve([])])
   .then(([catalog,classes])=>{if(!cancelled)setData({catalog,classes});})
   .catch(()=>{if(!cancelled)setCatalogError("Impossible de charger le catalogue scolaire. Cliquez sur Actualiser.");});
  return()=>{cancelled=true;};
 },[school,showLevel]);
 const current=data?.catalog.school_id===school?data:null;
 const years=current?.catalog.school_years??[];
 const selectedYear=current?preparationYear(current.catalog,year):"";
 const levels=current&&showLevel?preparationLevels(current.catalog,current.classes,selectedYear):[];
 const selectedLevel=levels.some(l=>String(l.id)===level)?level:String(levels[0]?.id??"");
 function selectSchool(id:string){setSchool(id);setData(null);setYear("");setLevel("");setCatalogError("");}
 return <div className="mt-3 space-y-3">
  <div className={"grid gap-3 "+(showLevel?"md:grid-cols-3":"sm:grid-cols-2")}>
   <label className="text-sm">Établissement<select aria-label="Établissement" className={field} value={school} disabled={!schools?.length} onChange={e=>selectSchool(e.target.value)}>
    {!schools?.length&&<option value="">{schoolError?"Chargement impossible":schools?"Aucun établissement autorisé":"Chargement…"}</option>}
    {schools?.map(s=><option key={s.id} value={s.id}>{s.name} — {s.code}</option>)}
   </select></label>
   <label className="text-sm">Année scolaire<select aria-label="Année scolaire" className={field} value={selectedYear} disabled={!years.length} onChange={e=>{setYear(e.target.value);setLevel("");}}>
    {!years.length&&<option value="">{catalogError?"Chargement impossible":!school?"Sélectionnez un établissement":current?"Aucune année disponible":"Chargement…"}</option>}
    {years.map(y=><option key={y.id} value={y.id}>{y.name}{y.is_current?" · Active":""}</option>)}
   </select></label>
   {showLevel&&<label className="text-sm">Niveau<select aria-label="Niveau" className={field} value={selectedLevel} disabled={!levels.length} onChange={e=>setLevel(e.target.value)}>
    {!levels.length&&<option value="">{catalogError?"Chargement impossible":!selectedYear?"Sélectionnez une année":"Aucun niveau de classe pour cette année"}</option>}
    {levels.map(l=><option key={l.id} value={l.id}>{l.name}</option>)}
   </select></label>}
  </div>
  {(schoolError||catalogError)&&<p role="alert" className="text-sm text-red-800">{schoolError||catalogError}</p>}
  <div role="status" className="rounded-xl bg-amber-50 border border-amber-100 p-3 text-sm text-amber-900">
   <p className="font-semibold">Préparation du périmètre — opérations financières verrouillées</p>
   <p className="mt-1">{realScopeClosed} Vous pouvez consulter et sélectionner les données scolaires existantes, sans créer de barème, de créance ni d’encaissement.</p>
  </div>
 </div>;
}
