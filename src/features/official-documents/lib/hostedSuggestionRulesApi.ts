import {useEffect,useState} from "react";
import {supabase} from "@/lib/supabaseClient";
import {isHostedPilot} from "./pedagogicalBulletinPilotApi";
import {type DraftScope} from "./pedagogicalBulletinDraftModel";
import {isSuggestionRuleRead,isSuggestionRules,defaultSuggestionRules,type SuggestionRuleRead,type SuggestionRules} from "./hostedSuggestionRulesModel";
async function call(scope:DraftScope,studentId:string,action:"read"|"save",version:number|null,policy:SuggestionRules|null){
 if(!isHostedPilot(scope,studentId))throw Error("Périmètre pilote indisponible");
 const {data,error}=await supabase.rpc("schoolnet_bulletin_v2_pilot_suggestion_rules",{p_school_id:scope.schoolId,p_period_id:scope.periodId,p_class_id:scope.classId,p_student_id:studentId,p_action:action,p_expected_version:version,p_policy:policy});
 if(error)throw error;
 if(!isSuggestionRuleRead(data,scope))throw Error("Paramètres non conformes");
 return data;
}
export const readSuggestionRules=(scope:DraftScope,studentId:string)=>call(scope,studentId,"read",null,null);
export async function saveSuggestionRules(scope:DraftScope,studentId:string,previous:SuggestionRuleRead,policy:SuggestionRules){
 if(!isSuggestionRuleRead(previous,scope)||!previous.canEdit||!isSuggestionRules(policy))throw Error("Paramètres non autorisés");
 const next=await call(scope,studentId,"save",previous.version,policy);
 if(next.version!==previous.version+1||!next.policy||next.policy.bands.some((b,i)=>b.min!==policy.bands[i].min||b.text!==policy.bands[i].text)||next.policy.distinctions.enabled!==policy.distinctions.enabled||next.policy.distinctions.honorRoll!==policy.distinctions.honorRoll||next.policy.distinctions.encouragement!==policy.distinctions.encouragement||next.policy.distinctions.congratulations!==policy.distinctions.congratulations)throw Error("Enregistrement à revérifier");
 return next;
}
export function useSuggestionRules(scope:DraftScope,studentId:string|null){
 const [value,setValue]=useState<{key:string;data:SuggestionRuleRead|null}|null>(null);
 const {schoolId,schoolYearId,classId,periodId}=scope;
 const key=[schoolId,schoolYearId,classId,periodId,studentId].join("|");
 const pilot=!!studentId&&isHostedPilot(scope,studentId);
 useEffect(()=>{
  if(!pilot||!studentId)return;
  let active=true;
  void readSuggestionRules({schoolId,schoolYearId,classId,periodId},studentId).then(data=>{if(active)setValue({key,data});}).catch(()=>{if(active)setValue({key,data:null});});
  return()=>{active=false;};
 },[schoolId,schoolYearId,classId,periodId,studentId,key,pilot]);
 const current=value?.key===key?value.data:null;
 // Non-pilot retains the existing generic editorial suggestions; a pilot read
 // failure never silently activates a shared or stale policy.
 return {policy:pilot?(current?current.policy??defaultSuggestionRules():null):defaultSuggestionRules(),version:pilot?current?.version??null:null,unavailable:pilot&&value?.key===key&&!current,loading:pilot&&value?.key!==key};
}
