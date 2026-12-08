// Fixture roles only. No credentials, Auth SDK or hosted session.
import {createContext,useContext} from "react";
export const accounts={
 approver:{id:"00000000-0000-4000-8000-000000000001",role:"school_admin",label:"Approbateur"},
 authorizer:{id:"00000000-0000-4000-8000-000000000002",role:"school_admin",label:"Responsable des autorisations"},
 publisher:{id:"00000000-0000-4000-8000-000000000003",role:"school_admin",label:"Responsable de publication"},
 parent:{id:"00000000-0000-4000-8000-000000000004",role:"parent",label:"Parent habilité"},
 student:{id:"00000000-0000-4000-8000-000000000005",role:"student",label:"Apprenant habilité"},
 otherParent:{id:"00000000-0000-4000-8000-000000000006",role:"parent",label:"Parent témoin"},
 otherStudent:{id:"00000000-0000-4000-8000-000000000007",role:"student",label:"Apprenant témoin"},
 teacher:{id:"00000000-0000-4000-8000-000000000008",role:"teacher",label:"Enseignant témoin"},
 otherAdmin:{id:"00000000-0000-4000-8000-000000000009",role:"school_admin",label:"Responsable sans mandat"}
};
export const FixtureAuth=createContext({user:null,loading:false});
export function useAuth(){return useContext(FixtureAuth)}
