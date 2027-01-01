import {test} from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {prepareScopedAnnualRollover as plan} from "../src/features/enrollments/lib/scopedAnnualRollover.ts";
const year=(id,name,start,end,current=false)=>({id,name,starts_on:start,ends_on:end,is_current:current});
const group=(id,sc,level,y,cap=null)=>({id,name:id,school_id:sc.startsWith("school:")?sc.slice(7):null,learning_context:sc.startsWith("school:")?"school":sc==="legacy"?"legacy_unclassified":sc,level_id:level,school_year_id:y,school_year:y==="now"?"2026-2027":"2027-2028",max_students:cap});
const row=(id,student,class_id,school_year_id="now",status="active")=>({enrollment_id:id,student_id:student,class_id,school_year_id,status,student_name:"Fictif "+student,enrollment_number:id,class_name:class_id});
function fixture(){return {years:[year("now","2026-2027","2026-09-01","2027-07-31",true),year("next","2027-2028","2027-09-01","2028-07-31")],levels:[{id:6,name:"6e",order_index:10},{id:7,name:"5e",order_index:20}],classes:[group("school-a","school:a",6,"now"),group("school-a-next","school:a",7,"next"),group("school-a-repeat","school:a",6,"next"),group("school-b-next","school:b",7,"next"),group("free","free_group",6,"now",15),group("free-next","free_group",7,"next",1),group("legacy","legacy",6,"now"),group("legacy-next","legacy",7,"next")],enrollments:[row("a","student-a","school-a"),row("b","student-b","free"),row("c","student-c","legacy")]}}
const selected=()=>new Map([["a",{decision:"re_enroll",classId:"school-a-next"}],["b",{decision:"re_enroll",classId:"free-next"}],["c",{decision:"leave",classId:""}]]);
test("un seul calendrier et trois périmètres distincts",()=>{const p=plan(fixture(),selected());assert.equal(p.complete,true);assert.equal(p.canWrite,false);assert.equal(p.source.id,"now");assert.equal(p.target.id,"next");assert.equal(p.scopes.length,3);});
test("lecture et décisions ne modifient jamais le registre",()=>{const d=fixture(),c=selected(),before=structuredClone([d,c]);plan(d,c);assert.deepEqual([d,c],before);});
test("aucune décision automatique, même avec une destination unique",()=>{const p=plan(fixture(),new Map());assert.equal(p.complete,false);assert.ok(p.lines.every(x=>x.state==="pending"));});
for(const [name,id,dest] of [["autre établissement","a","school-b-next"],["établissement vers libre","a","free-next"],["libre vers historique","b","legacy-next"],["historique vers établissement","c","school-a-next"],["niveau identique non redoublement","a","school-a-repeat"]]){
 test(name+" refusé",()=>{const c=selected();c.set(id,{decision:"re_enroll",classId:dest});const p=plan(fixture(),c);assert.equal(p.complete,false);assert.equal(p.lines.find(l=>l.row.enrollment_id===id).state,"invalid");});
}
test("redoublement explicite dans même établissement",()=>{const c=selected();c.set("a",{decision:"repeat",classId:"school-a-repeat"});assert.equal(plan(fixture(),c).complete,true);});
test("départ avec une classe interdit",()=>{const c=selected();c.set("c",{decision:"leave",classId:"legacy-next"});assert.equal(plan(fixture(),c).complete,false);});
test("choix absent et groupe plein par cumul",()=>{const d=fixture();d.enrollments.push(row("d","student-d","free"));const c=selected();c.set("d",{decision:"re_enroll",classId:"free-next"});const p=plan(d,c);assert.equal(p.complete,false);assert.deepEqual(p.overflow,["free-next"]);assert.equal(p.lines.filter(l=>l.scope==="free_group"&&l.state==="invalid").length,2);});
for(const [name,alter] of [
 ["année active double",d=>d.years[1].is_current=true],["année suivante absente",d=>d.years.pop()],["chevauchement",d=>d.years[1].starts_on="2027-07-01"],
 ["capacité inconnue",d=>d.classes.find(c=>c.id==="free-next").max_students=null],["contexte inconnu",d=>d.classes[0].learning_context="unexpected"],
 ["classe hors année",d=>d.classes[0].school_year="incorrect"],["niveau incohérent",d=>d.levels[1].order_index=10],
 ["doublon d'identité",d=>d.enrollments.push(row("dup","student-a","school-a"))],
 ["brouillon en source",d=>d.enrollments.push(row("draft","student-d","free","now","draft"))],
 ["dossier cible existant même clôturé",d=>d.enrollments.push(row("dst","existing","free-next","next","completed"))],
 ["actif hors année courante",d=>d.enrollments.push(row("dst","existing","free-next","next","active"))]
])test(name+" bloque la bascule",()=>{const d=fixture();alter(d);const p=plan(d,selected());assert.equal(p.complete,false);assert.ok(p.blockers.length>0);assert.equal(p.canWrite,false);});
test("décision périmée bloquée",()=>{const c=selected();c.set("unknown",{decision:"leave",classId:""});assert.equal(plan(fixture(),c).complete,false);});
test("le composant reste exclusivement en mémoire et ne peut écrire",()=>{
 const s=readFileSync(new URL("../src/features/enrollments/components/ScopedAnnualRolloverPanel.tsx",import.meta.url),"utf8");
 assert.doesNotMatch(s,/\.rpc\(|\.(insert|update|upsert|delete)\(|localStorage|sessionStorage|fetch\(|finalizeSchoolYearRollover|saveRolloverDecision/);
 const route=readFileSync(new URL("../src/features/admin/pages/AdminYearRollover.tsx",import.meta.url),"utf8");
 assert.match(route,/view\.kind === "forward" && mixedRegister/);assert.match(route,/<ScopedAnnualRolloverPanel/);
});
