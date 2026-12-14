import {createContext,useContext} from "react";
export const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0");
export const accounts={
 approver:{id:id(70),role:"school_admin",label:"Approbateur fictif"},
 authorizer:{id:id(71),role:"school_admin",label:"Autorisateur fictif"},
 publisher:{id:id(72),role:"school_admin",label:"Responsable publication fictif"},
 other:{id:id(73),role:"school_admin",label:"Administration non nommée"},
 teacher:{id:id(74),role:"teacher",label:"Enseignant fictif"},
 admin:{id:id(75),role:"admin",label:"Super Admin fictif"},
 demo:{id:id(76),role:"school_admin",isDemo:true,label:"Compte de démonstration"}
};
export const FixtureAuth=createContext({user:null,loading:false});
export const useAuth=()=>useContext(FixtureAuth);
