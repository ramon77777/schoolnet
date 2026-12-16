import {createContext,useContext} from "react";
export const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0");
export const accounts={
 admin:{id:id(90),role:"admin",label:"Super Admin fictif"},
 schoolAdmin:{id:id(10),role:"school_admin",label:"Administration scolaire fictive"},
 teacher:{id:id(8),role:"teacher",label:"Enseignant fictif"},
 demo:{id:id(91),role:"admin",isDemo:true,label:"Compte de démonstration"}
};
export const FixtureAuth=createContext({user:null,loading:false});
export const useAuth=()=>useContext(FixtureAuth);
