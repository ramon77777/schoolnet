// F3-D: real Chromium UI, deterministic synthetic teacher transport.
import assert from "node:assert/strict";
import {spawn} from "node:child_process";
import {mkdir,readFile} from "node:fs/promises";
import {join} from "node:path";
import {pathToFileURL} from "node:url";
assert.equal(process.env.CI,"true");
assert.match(await readFile("src/features/official-documents/lib/r25PublicationRelease.ts","utf8"),/SCHOOLNET_R25_RELEASED: boolean = false/);
const {chromium}=await import(pathToFileURL(join(process.env.RUNNER_TEMP,"schoolnet-visual-tools/node_modules/playwright/index.mjs")).href);
const origin="http://127.0.0.1:5179",artifacts=join(process.env.RUNNER_TEMP,"schoolnet-r25-teacher-visual");
await mkdir(artifacts,{recursive:true});
const child=spawn(process.execPath,["node_modules/vite/bin/vite.js","--config","tests/r25-teacher-visual/vite.config.mjs"],{stdio:["ignore","pipe","pipe"]});
let logs="";child.stdout.on("data",c=>logs+=c);child.stderr.on("data",c=>logs+=c);
let browser;
try{
 for(let i=0;i<80;i++){if(child.exitCode!==null)throw Error("Vite exited");try{if((await fetch(origin)).ok)break;}catch{}if(i===79)throw Error("Vite unavailable");await new Promise(r=>setTimeout(r,250));}
 browser=await chromium.launch({executablePath:process.env.SCHOOLNET_CHROME_PATH,args:["--no-sandbox"]});
 const context=await browser.newContext({viewport:{width:1280,height:900},serviceWorkers:"block"});
 const external=[],errors=[];
 await context.route("**/*",route=>{
  const url=new URL(route.request().url());
  if(url.origin===origin&&(url.protocol==="http:"||url.protocol==="https:"))return route.continue();
  external.push({protocol:url.protocol,host:url.host,origin:url.origin});return route.abort();
 });
 const page=await context.newPage();page.on("pageerror",e=>errors.push(e.message));
 const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0");
 const button=name=>page.getByRole("button",{name,exact:true}),txt=value=>page.getByText(value,{exact:true});
 const pick=label=>page.locator("label").filter({hasText:new RegExp("^"+label)}).locator("select");
 const visible=async loc=>loc.waitFor({state:"visible",timeout:15000});
 const head=()=>page.getByRole("heading",{name:"Préparation des bulletins",level:1,exact:true});
 const audit=()=>page.evaluate(()=>window.__r25TeacherAudit());
 const writes=async expected=>assert.deepEqual((await audit()).writes.map(w=>w.endpoint),expected);
 const actor=async key=>pick("Acteur de test").selectOption(key),scenario=async key=>pick("Scénario de recette").selectOption(key);
 const list=()=>page.getByRole("region",{name:"Dossiers pédagogiques attribués"});
 const section=name=>page.locator("section").filter({has:page.getByRole("heading",{name,level:3,exact:true})});
 // Prefer the innermost named content sections; the outer workspace does
 // not nest section headings within another <section>.
 const loaded=()=>visible(page.getByRole("heading",{name:"État du dossier",exact:true}));
 const status=async name=>visible(section("État du dossier").getByText(name,{exact:true}));
 const absent=async name=>assert.equal(await button(name).count(),0,"Unexpected action "+name);
 async function noAdminActions(){
  for(const name of ["Approuver la révision","Approuver le bulletin","Autoriser une correction","Confirmer le conseil de classe","Retourner la décision du conseil","Vérifier et enregistrer l’identité","Publier le bulletin","Finaliser la publication","Générer le bulletin PDF","Enregistrer le visa administratif"])await absent(name);
  assert.equal(await page.getByRole("region",{name:"Préparation du bulletin et visa"}).count(),0);
 }
 async function school(n=1){await visible(head());await pick("Sélectionner un établissement actif").selectOption(id(n));await visible(list());}
 const noRows=()=>visible(list().getByText(/Aucun dossier attribué sur cette page/));
 async function open(){await school();await list().getByRole("button").filter({hasText:"Élève fictif"}).click();await loaded();}
 const snap=async name=>{assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+1),"Horizontal overflow "+name);await page.screenshot({path:join(artifacts,name+".png"),fullPage:true});};
 async function confirm({cancel=false,stale=false}={}){
  const review=page.getByRole("region",{name:"Confirmation de la décision"});await visible(review);
  const commit=review.getByRole("button",{name:"Confirmer la décision",exact:true});
  assert.ok(await commit.isDisabled());
  if(cancel){await review.getByRole("button",{name:"Annuler",exact:true}).click();assert.equal(await review.count(),0);return;}
  await review.getByRole("checkbox").check();assert.ok(await commit.isEnabled());await commit.click();
  if(stale)await visible(page.getByRole("alert").filter({hasText:"Aucun renvoi automatique n’est effectué"}));
  else await visible(txt("Décision enregistrée. Les contrôles du dossier sont actualisés."));
  await loaded();
 }
 const appreciation=name=>page.getByRole("region",{name,exact:true});
 const sub="Appréciation de la matière",general="Synthèse du professeur principal";
 async function readApp(name){
  const box=appreciation(name);await box.getByRole("button",{name:"Lire et saisir",exact:true}).click();
  const field=box.getByRole("textbox",{name:"Nouvelle appréciation",exact:true});
  await visible(field);return {box,field,prepare:box.getByRole("button",{name:"Préparer la nouvelle version",exact:true})};
 }
 async function stageApp(name,value){
  const {field,prepare}=await readApp(name);await field.fill(value);assert.ok(await prepare.isEnabled());await prepare.click();
 }
 async function writeApp(name,value){await stageApp(name,value);await confirm();}
 const subject=()=>section("Résultats et visas des matières");
 const council=()=>section("Conseil de classe");
 const visaState=async value=>visible(subject().getByText(value,{exact:true}));
 const councilState=async value=>visible(council().getByText(value,{exact:true}));
 async function sign(){await button("Viser la matière").click();await confirm();await visaState("Visa valide");}
 async function externalEvent(name){
  await button(name).click();await visible(txt("Événement fictif enregistré. Actualisez le dossier."));
  await button("Actualiser le dossier").click();await loaded();
 }
 async function propose(ref){
  const area=council();await area.getByLabel("Date du conseil *",{exact:true}).fill("2026-12-09");
  await area.getByLabel("Référence du procès-verbal *",{exact:true}).fill(ref);
  await area.getByRole("textbox",{name:"Appréciation du conseil *",exact:true}).fill("QA conseil de classe");
  // The real Choice wraps its select and option text in a label.
  // Scope to the council form and its exact leading label instead of
  // assuming the computed accessible name excludes all option text.
  const distinction=area.locator("form label").filter({hasText:/^Distinction/}).locator("select");
  await visible(distinction);
  assert.equal(await distinction.count(),1);
  assert.equal(await distinction.locator('option[value="honor_encouragement"]').count(),1);
  await distinction.selectOption("honor_encouragement");
  assert.equal(await distinction.inputValue(),"honor_encouragement");
  await button("Proposer le conseil de classe").click();await confirm();await councilState("Proposé");
  assert.equal((await audit()).council.decision.distinction,"honor_encouragement");
  await noAdminActions();
 }
 async function submit(revision=false){
  const name=revision?"Soumettre la nouvelle révision":"Soumettre le bulletin",b=button(name);await visible(b);assert.ok(await b.isDisabled(),"Attendance acknowledgment mandatory");
  await page.getByRole("checkbox",{name:/Je confirme avoir constaté que l’assiduité est indéterminée/}).check();
  await b.click();await confirm();await noAdminActions();await absent(name);
 }
 await page.goto(origin);await school(99);await noRows();await school();
 await page.getByRole("searchbox",{name:"Rechercher sur cette page",exact:true}).fill("inexistant");await visible(txt("Aucun résultat sur cette page."));
 await page.getByRole("searchbox",{name:"Rechercher sur cette page",exact:true}).fill("eleve");
 await list().getByRole("button").filter({hasText:"Élève fictif"}).click();await status("En préparation");await noAdminActions();
 await visible(subject().getByText(/0,00 \/ 20/));await visible(page.getByText("Assiduité indéterminée — aucune séance observée",{exact:true}));
 await absent("Soumettre le bulletin");await absent("Proposer le conseil de classe");

 let a=await readApp(sub);assert.ok(await a.prepare.isDisabled());
 await a.field.fill("   ");assert.ok(await a.prepare.isDisabled());await a.field.fill("a".repeat(1001));assert.ok(await a.prepare.isDisabled());
 await a.box.getByRole("button",{name:"Annuler la saisie"}).click();assert.ok(await a.prepare.isDisabled());
 await a.box.locator("summary").filter({hasText:"Historique des appréciations"}).click();
 assert.equal(await a.box.locator("ol li").count(),20);
 await a.box.getByRole("button",{name:"Versions antérieures"}).click();
 await visible(a.box.getByText("Historique fictif 1",{exact:true}));assert.equal(await a.box.locator("ol li").count(),1);
 await a.box.getByRole("button",{name:"Précédent",exact:true}).click();await visible(a.box.getByText(/Page 1 · Versions/));assert.equal(await a.box.locator("ol li").count(),20);
 await a.field.fill("QA appréciation de mathématiques");await a.prepare.click();await confirm({cancel:true});await writes([]);
 await a.prepare.click();await confirm();await writes(["appreciation_write"]);
 a=await readApp(sub);assert.equal(await a.field.inputValue(),"QA appréciation de mathématiques");await snap("01-appreciation-historique");
 await writeApp(general,"QA synthèse du professeur principal");await writes(["appreciation_write","appreciation_write"]);
 console.log("PASS F3-D nominated scope, read-only marks and identity, appreciation validation, pagination and explicit version history");

 await sign();await button("Révoquer le visa").click();await confirm();await visaState("Visa révoqué");await absent("Soumettre le bulletin");
 await sign();await propose("PV-QA-01");await absent("Soumettre le bulletin");await externalEvent("Simuler la confirmation externe");await councilState("Confirmé");
 await writeApp(sub,"QA appréciation rectifiée après visa");await visaState("À revoir : source modifiée");await councilState("À revoir : source modifiée");await absent("Soumettre le bulletin");await snap("02-controles-obsoletes");
 await sign();await externalEvent("Simuler le retour externe");await councilState("Retourné");
 await propose("PV-QA-02");await externalEvent("Simuler la confirmation externe");await councilState("Confirmé");
 await visible(page.getByRole("heading",{name:"Projection avant soumission",exact:true}));await snap("03-projection-prete");
 await submit();await status("Bulletin soumis · R1");await visible(page.getByRole("heading",{name:"Projection figée · R1",exact:true}));
 assert.equal((await audit()).case.revision,1);assert.equal((await audit()).case.snapshots[0].averageOn20,0);assert.equal((await audit()).case.snapshots[0].comments[0].body,"QA appréciation rectifiée après visa");
 assert.deepEqual((await audit()).externalEvents,["confirm","return","confirm"]);
 assert.equal(await appreciation(sub).count(),0);await snap("04-R1-soumis");
 console.log("PASS F3-D visa sign/revoke, invalidation on correction, external council confirmation, attendance acknowledgment and frozen first submission");

 await page.setViewportSize({width:390,height:844});
 for(const [key,label,revision] of [["correction","Correction demandée · R1",1],["refusal","Refusé · R1",1],["reopened","Bulletin approuvé · R2",2]]){
  await scenario(key);await open();await status(label);await noAdminActions();await absent("Soumettre la nouvelle révision");
  const initial=(await audit()).case;
  if(key==="reopened"){
   await visible(page.getByText(/Autorisation enregistrée. R2 reste figée/));
   await pick("Version à consulter").selectOption("1");await visible(page.getByRole("heading",{name:"Version historique · R1",exact:true}));
   assert.equal(await appreciation(general).count(),0);await absent("Soumettre la nouvelle révision");await writes([]);
   await pick("Version à consulter").selectOption("");await loaded();
  }
  await writeApp(general,"QA correction de la synthèse "+key);await councilState("À revoir : source modifiée");await absent("Soumettre la nouvelle révision");
  await externalEvent("Simuler le retour externe");await propose("PV-QA-"+key);await externalEvent("Simuler la confirmation externe");
  await visible(page.getByRole("heading",{name:"Nouvelle soumission · R"+(revision+1),exact:true}));await snap("05-"+key+"-pret");
  await submit(true);await status("Bulletin soumis · R"+(revision+1));
  const after=(await audit()).case;assert.equal(after.revision,revision+1);assert.deepEqual(after.snapshots.slice(0,revision),initial.snapshots);
  assert.deepEqual(after.events.slice(0,initial.events.length),initial.events);assert.deepEqual(after.reopening.history,initial.reopening.history);
  await writes(["appreciation_write","council_write","revision_submit"]);
  assert.equal((await audit()).writes.at(-1).body.p_version,3*revision);
  await pick("Version à consulter").selectOption(String(revision));
  const frozen=section("Version historique · R"+revision);await visible(frozen.getByText(initial.snapshots.at(-1).comments[1].body,{exact:true}));
  assert.equal(await appreciation(general).count(),0);await absent("Soumettre la nouvelle révision");await snap("06-"+key+"-historique");
  console.log("PASS F3-D "+key+" R"+revision+" -> R"+(revision+1)+" new actual UI submission, historical projection immutable");
 }

 await scenario("published");await open();await status("Bulletin approuvé · R1");await visible(page.getByText(/Un retrait explicite est obligatoire/));await noAdminActions();
 assert.equal(await appreciation(sub).count(),0);await absent("Soumettre la nouvelle révision");await writes([]);
 await scenario("limit");await open();await status("Bulletin approuvé · R50");await visible(txt("R50 : aucune réouverture supplémentaire autorisée."));await noAdminActions();await absent("Soumettre la nouvelle révision");await writes([]);
 console.log("PASS F3-D published and R50 frozen, no teacher approval or reopening privileges");

 await page.setViewportSize({width:1280,height:900});
 await scenario("stale");await open();await stageApp(sub,"QA saisie devenue obsolète");
 await button("Simuler la modification concurrente").click();await confirm({stale:true});await writes([]);
 a=await readApp(sub);assert.equal(await a.field.inputValue(),"Modification concurrente fictive");assert.ok(await a.prepare.isDisabled());await snap("07-concurrence");
 console.log("PASS F3-D stale appreciation denied, re-read without overwrite or automatic retry");

 await scenario("expired");await school();await noRows();await writes([]);
 await scenario("draft");await actor("other");await school();await noRows();await writes([]);
 for(const key of ["approver","admin","parent","student","demo"]){await actor(key);await visible(txt("Accès au laboratoire refusé pour cet acteur."));assert.equal(await head().count(),0);await writes([]);}
 await actor("teacher");await open();await noAdminActions();
 await page.reload();await open();await writes([]);
 assert.deepEqual(await page.evaluate(()=>[localStorage.length,sessionStorage.length]),[0,0]);
 assert.deepEqual(external,[],"External requests forbidden");assert.deepEqual(errors,[],"Unexpected page errors");
 console.log("PASS R25 F3-D TEACHER BROWSER: actual React UI, synthetic transport, scoped actors, expired scope, immutable revisions, mobile, no external requests or persistence");
}finally{if(browser)await browser.close();child.kill();if(logs.includes("error")||logs.includes("Error"))console.log(logs.slice(-4000));}
