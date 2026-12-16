import {createContext,useContext} from "react";
export const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0");
export const accounts={
 teacher:{id:id(70),role:"teacher",label:"Professeur principal fictif"},
 other:{id:id(71),role:"teacher",label:"Professeur non nommé"},
 approver:{id:id(72),role:"school_admin",label:"Approbateur fictif"},
 admin:{id:id(73),role:"admin",label:"Super Admin fictif"},
 parent:{id:id(74),role:"parent",label:"Parent fictif"},
 student:{id:id(75),role:"student",label:"Élève fictif"},
 demo:{id:id(76),role:"teacher",isDemo:true,label:"Compte de démonstration"}
};
export const FixtureAuth=createContext({user:null,loading:false});
export const useAuth=()=>useContext(FixtureAuth);
