import {test} from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {allowedAnnualActions as actions,annualCommand as command,createAnnualCandidateApi} from "../src/features/enrollments/lib/scopedAnnualDecisions.ts";
const row=(over={})=>({source_enrollment_id:"source",student_id:"fictif",student_name:"Fictif",source_class_id:"class",school_id:"a",source_class:"6e",learning_context:"school",target_year_id:"next",version:0,state:"pending",decision:null,target_class_id:null,target_class_name:null,source_valid:true,target_options:[{id:"next-class",name:"5e A",decision:"re_enroll"},{id:"repeat",name:"6e B",decision:"repeat"}],own_family_response:false,...over});
test("responsable établissement seul propose et valide",()=>{assert.deepEqual(actions("school_admin",row()),["propose"]);assert.deepEqual(actions("school_admin",row({state:"proposed",version:1})),["propose","approve"]);assert.deepEqual(actions("admin",row()),[]);});
test("responsable hors établissement non autorisé par le client",()=>assert.deepEqual(actions("school_admin",row({learning_context:"free_group",school_id:null})),[]));
test("administration centrale SG propose puis vérifie",()=>{const sg=row({learning_context:"free_group",school_id:null});assert.deepEqual(actions("admin",sg),["propose"]);assert.deepEqual(actions("admin",{...sg,state:"family_confirmed",version:2}),["propose","verify"]);});
test("historique central sans confirmation familiale inventée",()=>assert.deepEqual(actions("admin",row({learning_context:"legacy_unclassified",school_id:null,state:"proposed",version:1})),["propose","approve"]));
test("parent lecture et confirmation/refus ciblés",()=>{const sg=row({learning_context:"free_group",school_id:null,state:"proposed",version:1});assert.deepEqual(actions("parent",sg),["confirm","decline"]);assert.deepEqual(actions("parent",row()),[]);});
test("parent retire exclusivement son propre accord",()=>{const sg=row({learning_context:"free_group",school_id:null,state:"approved",version:3});assert.deepEqual(actions("parent",sg),[]);assert.deepEqual(actions("parent",{...sg,own_family_response:true}),["withdraw"]);});
test("source invalide désactive toutes les actions",()=>{for(const role of ["admin","school_admin","parent"])assert.deepEqual(actions(role,row({source_valid:false})),[]);});
test("proposition ciblée explicite, aucun acteur fourni",()=>assert.deepEqual(command("school_admin",row(),"propose","re_enroll","next-class"),{p_enrollment:"source",p_target:"next",p_action:"propose",p_version:0,p_decision:"re_enroll",p_class:"next-class",p_note:null}));
for(const [name,decision,target] of [["autre classe","re_enroll","foreign"],["niveau incorrect","re_enroll","repeat"],["absence de classe","repeat",undefined],["départ et classe","leave","next-class"]])test(name+" refusé",()=>assert.throws(()=>command("school_admin",row(),"propose",decision,target)));
test("départ sans classe",()=>assert.equal(command("school_admin",row(),"propose","leave").p_class,null));
test("l'action transmet une version explicite",()=>assert.equal(command("school_admin",row({state:"proposed",version:3}),"approve").p_version,3));
test("version invalide refusée",()=>assert.throws(()=>command("school_admin",row({version:-1}),"propose","leave")));
test("note familiale et pas d'acteur client",()=>{const sg=row({learning_context:"free_group",school_id:null,state:"family_confirmed",version:2});assert.throws(()=>command("admin",sg,"verify",undefined,undefined,"court"));const x=command("admin",sg,"verify",undefined,undefined,"  Note de vérification fictive  ");assert.equal(x.p_note,"Note de vérification fictive");assert.equal(x.p_decision,null);assert.ok(!Object.keys(x).some(k=>k.includes("actor")||k.includes("parent")));});
test("aucune opération de bascule n'est constructible",()=>assert.throws(()=>command("admin",row(),"finalize")));
test("candidat SQL et interface ne sont pas activés en production",()=>{
 const sql=readFileSync(new URL("../supabase/proposals/20270101_schoolnet_lot5d_scoped_annual_decisions_SANDBOX_ONLY.sql",import.meta.url),"utf8");
 const ui=readFileSync(new URL("../src/features/enrollments/components/ScopedAnnualDecisionsCandidate.tsx",import.meta.url),"utf8");
 const route=readFileSync(new URL("../src/features/admin/pages/AdminYearRollover.tsx",import.meta.url),"utf8");
 assert.match(sql,/current_database\(\)<>'schoolnet_lot5d_ci'/); assert.match(sql,/REVOKE ALL ON FUNCTION/);
 assert.doesNotMatch(sql,/\b(?:UPDATE|INSERT INTO|DELETE FROM)\s+public\.(?:student_enrollments|school_years|class_students|profiles|public_enrollment_requests)\b/i);
 assert.doesNotMatch(sql,/INSERT INTO schoolnet_private\.sg_admission_intents|CREATE FUNCTION public\./);
 assert.doesNotMatch(ui,/from .*supabase|\.rpc\(|localStorage|sessionStorage|fetch\(/);
 assert.doesNotMatch(route,/ScopedAnnualDecisionsCandidate/);
});

test("adaptateur utilise exclusivement les trois fonctions privées du candidat",async()=>{
 const calls=[];const api=createAnnualCandidateApi(async(name,args)=>{calls.push([name,args]);return name.endsWith("list_v9")?[row()]:name.endsWith("action_v9")?{version:1,can_write_enrollments:false}:{structurally_valid:true,decisions_verified:true,can_write:false,can_write_enrollments:false,activation_required:true};});
 await api.list("next",null,25);await api.action(command("school_admin",row(),"propose","leave"));await api.ready("now","next");
 assert.deepEqual(calls.map(c=>c[0]),["annual_rollover_list_v9","annual_rollover_action_v9","annual_rollover_ready_v9"]);
 assert.deepEqual(calls[0][1],{p_target:"next",p_after:null,p_limit:25});
});
test("adaptateur rejette une fausse autorisation de bascule",async()=>{
 const api=createAnnualCandidateApi(async()=>({structurally_valid:true,decisions_verified:true,can_write:true,can_write_enrollments:true,activation_required:false}));
 await assert.rejects(api.ready("now","next"));await assert.rejects(api.action(command("school_admin",row(),"propose","leave")));
});
