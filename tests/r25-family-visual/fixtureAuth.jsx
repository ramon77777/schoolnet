import {createContext,useContext} from "react";
export const FixtureAuth=createContext({user:null,loading:false});
export const useAuth=()=>useContext(FixtureAuth);
