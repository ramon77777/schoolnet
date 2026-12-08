import {lazy,Suspense} from "react";
import {Navigate} from "react-router-dom";
import {isS4D3LLocalLab,isS4D3LLabRequested} from "../lib/schoolBulletinLocalLabGuard";
import type {LabReaderRole} from "../lib/schoolBulletinFamilyLabApi";

const FamilyLab=lazy(()=>import("./SchoolnetV2FamilyLab"));
export default function SchoolnetV2FamilyLabGate({viewerRole}:{viewerRole:LabReaderRole}){
 const permitted=typeof window!=="undefined"&&isS4D3LLocalLab({
  dev:import.meta.env.DEV,
  explicitLabOptIn:import.meta.env.VITE_SCHOOLNET_S4D3L_LAB,
  locationHostname:window.location.hostname,
  supabaseUrl:String(import.meta.env.VITE_SUPABASE_URL??""),
 })&&isS4D3LLabRequested(import.meta.env.DEV,window.location.search);
 if(!permitted)return <Navigate to={
  viewerRole==="parent"?"/app/parent/report-cards":"/app/student/report-cards"
 } replace/>;
 return <Suspense fallback={<p className="sn-card p-6" role="status">
  Chargement du laboratoire de bulletins V2…</p>}>
  <FamilyLab viewerRole={viewerRole}/>
 </Suspense>;
}
