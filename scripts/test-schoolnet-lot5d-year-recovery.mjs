// Node 24, tests hors réseau. Le registre reprend les relations et dates observées,
// sans identités, numéros, identifiants, notes ou autre donnée individuelle.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { reviewYears, simulateRecovery, countedRows } from "../src/features/enrollments/lib/schoolYearRecovery.ts";
const today = "2026-12-16";
const year = (id,name,starts_on,ends_on) => ({id,name,starts_on,ends_on,is_current:id==="current"});
const group = (id,name,level_id,school_year_id,school_year,official=false) => ({
  id,name,level_id,school_year_id,school_year,school_id:official?"local":null,
  learning_context:official?"school":"legacy_unclassified",
});
const row = (enrollment_id,student_id,school_year_id,class_id) => ({
  enrollment_id, student_id, school_year_id, class_id, status:"active",
});
function observed() {
  return {
    years:[year("next","2027-2028","2027-09-01","2028-07-31"),
           year("previous","2025-2026","2025-09-01","2026-07-31"),
           year("current","2026-2027","2026-09-15","2027-06-15")],
    levels:[{id:8,name:"5e",order_index:2},{id:4,name:"6e",order_index:1}],
    classes:[group("before","6e A",4,"previous","2025-2026"),
             group("college","6e A",4,"current","2026-2027",true),
             group("other","6e B",4,"current","2026-2027")],
    enrollments:[row("existing","two","current","other"),row("old","one","previous","before")],
  };
}
function withNextClass() {
  const d=observed();d.classes.push(group("fifth","5e",8,"current","2026-2027"));return d;
}
function review(data=observed()) {
  const r=reviewYears(data,today);assert.equal(r.kind,"recovery");return r;
}
const choose = (decision="re_enroll", classId="") => new Map([["old",{decision,classId}]]);
function run(data=observed(),choices=choose()) {
  const s=simulateRecovery(review(data),choices); assert.equal(s.canWrite,false);return s;
}

test("Le registre retrouve le dossier précédent sans proposer une bascule de plus",()=>{
  const r=review();assert.equal(r.previous.name,"2025-2026");assert.equal(r.current.name,"2026-2027");
  assert.deepEqual(r.sources.map(e=>e.enrollment_id),["old"]);assert.equal(r.protectedCount,1);
});
test("Cas observé — passage en 5e demandé, aucune division admissible",()=>{
  const s=run();assert.equal(s.pending,1);assert.equal(s.projection,null);
  assert.equal(s.lines[0].level,"5e");assert.equal(s.lines[0].status,"no-class");
  assert.deepEqual(s.lines[0].options,[]);assert.match(s.lines[0].message,/5e en 2026-2027/);
});
test("Aucune décision par défaut, même avec une division disponible",()=>{
  const s=run(withNextClass(),new Map());assert.equal(s.lines[0].status,"pending");assert.equal(s.complete,false);
});
test("Le catalogue ne sélectionne jamais automatiquement la seule classe possible",()=>{
  assert.equal(run(withNextClass()).lines[0].status,"choose");
});
test("Une division explicitement choisie préserve l’élève déjà inscrit en 6e B",()=>{
  const s=run(withNextClass(),choose("re_enroll","fifth"));assert.equal(s.complete,true);
  assert.deepEqual(s.projection,{yearId:"current",existingUnchanged:1,toClose:1,newRegistrations:1,departures:0});
});
test("Répéter la simulation conserve le registre, les choix et le résultat",()=>{
  const data=withNextClass(), choice=choose("re_enroll","fifth"), original=structuredClone({data,choice});
  const a=run(data,choice),b=run(data,choice);
  assert.deepEqual(a,b);assert.deepEqual({data,choice},original);
});
test("Un dossier source clôturé ne revient pas dans la reprise",()=>{
  const data=observed();data.enrollments[1].status="completed";
  data.enrollments.push(row("done","one","current","other"));
  assert.equal(reviewYears(data,today).kind,"forward");
});
test("Le redoublement ne propose que le niveau de départ et exclut la 6e officielle",()=>{
  const s=run(withNextClass(),choose("repeat","other"));
  assert.deepEqual(s.lines[0].options.map(c=>c.id),["other"]);assert.equal(s.complete,true);
});
test("Un départ ne génère aucune nouvelle inscription",()=>{
  const s=run(observed(),choose("leave"));assert.equal(s.projection.newRegistrations,0);
  assert.equal(s.projection.departures,1);assert.equal(s.projection.existingUnchanged,1);
});
test("Pas de projection partielle quand un dossier reste en attente",()=>{
  const data=withNextClass();data.enrollments.push(row("old2","three","previous","before"));
  const s=run(data,choose("re_enroll","fifth"));assert.equal(s.pending,1);assert.equal(s.projection,null);
});
test("Un choix d’une ancienne consultation est rejeté",()=>{
  const c=choose("leave");c.set("stale",{decision:"leave",classId:""});
  const s=run(observed(),c);assert.equal(s.outdated,true);assert.equal(s.projection,null);
});
for(const [name,decision,destination] of [
  ["Promotion latérale refusée","re_enroll","other"],["Redoublement avec changement de niveau refusé","repeat","fifth"],
  ["Classe de l’établissement écartée","repeat","college"],["Départ avec affectation refusé","leave","other"],
  ["Décision non reconnue","move","fifth"],["Classe de 2025 refusée","repeat","before"],
  ["Attente avec affectation refusée","pending","other"],
]) test(name,()=>{
  const s=run(withNextClass(),choose(decision,destination));
  assert.equal(s.lines[0].status,"invalid");assert.equal(s.projection,null);
});
for(const [name,alter] of [
  ["Aucune année courante",d=>d.years[2].is_current=false],
  ["Plusieurs années courantes",d=>d.years[1].is_current=true],
  ["Années qui se chevauchent",d=>d.years[1].ends_on="2026-09-15"],
  ["Date impossible",d=>d.years[1].ends_on="2026-02-30"],
  ["Année active ne couvrant pas la date de la reprise",d=>d.years[2].starts_on="2027-01-01"],
  ["Inscription active dans le futur",d=>d.enrollments[1].school_year_id="next"],
  ["Année source inconnue",d=>d.enrollments[1].school_year_id="missing"],
  ["Deux dossiers pour le même élève en origine",d=>d.enrollments.push(row("dup","one","previous","before"))],
  ["Même identifiant de dossier",d=>d.enrollments[0].enrollment_id="old"],
  ["Classe source absente",d=>d.classes.shift()],
  ["Classe d’une autre année",d=>d.classes[0].school_year_id="current"],
  ["Classe source officielle",d=>d.classes[0].school_id="local"],
  ["Contexte inconnu",d=>d.classes[0].learning_context=null],
  ["Niveau de départ absent",d=>d.levels.pop()],
  ["Statut inattendu",d=>d.enrollments[1].status="unknown"],
]) test(name,()=>{const d=observed();alter(d);assert.equal(reviewYears(d,today).kind,"blocked");});
for (const status of ["active","draft","withdrawn","cancelled","completed"])
  test("Rapprochement manuel si le même élève possède déjà un dossier "+status,()=>{
    const d=observed();d.enrollments[0].student_id="one";d.enrollments[0].status=status;
    assert.equal(reviewYears(d,today).kind,"blocked");
  });
test("Une vraie 5e officielle ne devient pas une classe du registre historique",()=>{
  const d=withNextClass();d.classes[3].learning_context="school";d.classes[3].school_id="local";
  assert.equal(run(d).lines[0].status,"no-class");
});
test("Une classe de l’année suivante ne peut pas servir à la reprise",()=>{
  const d=withNextClass();d.classes[3].school_year_id="next";
  assert.equal(run(d).lines[0].status,"no-class");
});
test("Rapprochement historique par libellé seulement si l’identifiant d’année manque",()=>{
  const d=withNextClass();d.classes[3].school_year_id=null;assert.equal(run(d).lines[0].status,"choose");
  d.classes[3].school_year="2025-2026";assert.equal(run(d).lines[0].status,"no-class");
});
test("Ne pas inventer le niveau supérieur en cas d’ambiguïté ou de fin de cycle",()=>{
  const d=withNextClass();d.levels[0].order_index=1;assert.equal(run(d).lines[0].status,"no-level");
  d.levels.shift();assert.equal(run(d).lines[0].status,"no-level");
});
test("Lecture incomplète, refusée ou sans total",()=>{
  for(const r of [{data:[],count:1},{data:null,count:0},{data:[],count:null},{data:[],count:0,error:{}}])
    assert.throws(()=>countedRows(r),/incomplète/);
  assert.deepEqual(countedRows({data:[1],count:1,error:null}),[1]);
});
const source = path => readFileSync(new URL("../src/features/"+path,import.meta.url),"utf8");
test("La reprise n’utilise que les lectures du registre et aucun stockage navigateur",()=>{
  const projection=source("enrollments/lib/schoolYearRecoveryApi.ts");
  const files=projection+source("enrollments/lib/schoolYearRecovery.ts")+source("enrollments/components/YearRecoveryPanel.tsx");
  assert.deepEqual([...files.matchAll(/\.rpc\("([^"]+)"/g)].map(m=>m[1]),["get_admin_student_enrollments"]);
  assert.equal((projection.match(/count: "exact"/g)??[]).length,4);
  assert.doesNotMatch(files,/\.from\("profiles"|\.(insert|update|upsert|delete)\(|fetch\(|localStorage|sessionStorage|finalizeSchoolYearRollover|saveRolloverDecision|\.invoke\(/);
});
test("La page réinitialise le registre par session et sépare la reprise du passage normal",()=>{
  const s=source("admin/pages/AdminYearRollover.tsx");
  assert.match(s,/user\.role !== "admin" \|\| user\.isDemo/);assert.match(s,/key=\{user\.id .*revision\}/);
  assert.match(s,/if \(view\.kind !== "forward"\) return <>/);assert.match(s,/<YearRecoveryPanel review=\{view\}/);
  assert.ok(s.indexOf("return <ForwardYearRollover")<s.indexOf("await getRolloverRecords("));
  assert.doesNotMatch(s,/getAdminEnrollmentCatalog\(|getAdminEnrollments\(/);
});
