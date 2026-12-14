// F.3-B: actual React interactions on synthetic transport, never hosted.
import assert from "node:assert/strict";
import {spawn} from "node:child_process";
import {mkdir,readFile} from "node:fs/promises";
import {join} from "node:path";
import {pathToFileURL} from "node:url";
assert.equal(process.env.CI,"true");
assert.match(await readFile("src/features/official-documents/lib/r25PublicationRelease.ts","utf8"),/SCHOOLNET_R25_RELEASED: boolean = false/);
const {chromium}=await import(pathToFileURL(join(process.env.RUNNER_TEMP,"schoolnet-visual-tools/node_modules/playwright/index.mjs")).href);
const origin="http://127.0.0.1:5177",artifacts=join(process.env.RUNNER_TEMP,"schoolnet-r25-admin-visual");
await mkdir(artifacts,{recursive:true});
const child=spawn(process.execPath,["node_modules/vite/bin/vite.js","--config","tests/r25-visual/vite.config.mjs"],{stdio:["ignore","pipe","pipe"]});
let logs="";child.stdout.on("data",c=>logs+=c);child.stderr.on("data",c=>logs+=c);
let browser;
try{
 for(let i=0;i<80;i++){if(child.exitCode!==null)throw Error("Vite exited");try{if((await fetch(origin)).ok)break;}catch{}if(i===79)throw Error("Vite unavailable");await new Promise(r=>setTimeout(r,250));}
 browser=await chromium.launch({executablePath:process.env.SCHOOLNET_CHROME_PATH,args:["--no-sandbox"]});
 const context=await browser.newContext({viewport:{width:1280,height:900},serviceWorkers:"block"});
 const external=[],errors=[];
 await context.route("**/*",route=>{const url=new URL(route.request().url());if(url.origin===origin)return route.continue();external.push(url.origin);return route.abort();});
 const page=await context.newPage();page.on("pageerror",e=>errors.push(e.message));
 const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0");
 const button=name=>page.getByRole("button",{name,exact:true}),text=value=>page.getByText(value,{exact:true});
 const visible=async loc=>loc.waitFor({state:"visible",timeout:15000});
 const pick=label=>page.locator("label").filter({hasText:new RegExp("^"+label)}).locator("select");
 const audit=()=>page.evaluate(()=>window.__r25VisualAudit());
 const choose=async scenario=>{await pick("Scénario de recette").selectOption(scenario);};
 const absent=async name=>assert.equal(await button(name).count(),0,"Unexpected action: "+name);
 const selectSchool=async(n=1)=>{await pick("Établissement à administrer").selectOption(id(n));await visible(page.getByRole("heading",{name:"Périmètres et circuits enregistrés"}));};
 const selectScope=async()=>{await pick("Dossier à superviser").selectOption(id(11));await visible(page.getByRole("region",{name:"État du circuit"}));};
 const stateText=async s=>visible(page.getByRole("region",{name:"État du circuit"}).getByText(s,{exact:true}));
 const success=async()=>visible(text("Décision enregistrée. Sélectionnez à nouveau le dossier pour consulter l’état actualisé."));
 const after=async()=>{await success();await selectScope();};
 const snapshot=async name=>{assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+1),"Horizontal overflow: "+name);await page.screenshot({path:join(artifacts,name+".png"),fullPage:true});};
 async function confirm(name,reason,{days=false,cancel=false}={}){
  await button(name).click();
  const field=page.getByRole("textbox",{name:/Motif obligatoire/}),commit=button("Confirmer");
  await visible(field);assert.ok(await commit.isDisabled(),"Reason required");
  await field.fill("abc");assert.ok(await commit.isDisabled(),"Minimum length required");
  if(cancel){await button("Annuler").click();assert.equal(await field.count(),0);return;}
  await field.fill(reason);
  if(days)await pick("Durée maximale demandée").selectOption("7");
  assert.ok(await commit.isEnabled());await commit.click();
 }
 const checkWrites=async expected=>assert.deepEqual((await audit()).writes.map(w=>w.endpoint),expected);
 await page.goto(origin);await visible(page.getByRole("heading",{name:"Habilitations des bulletins"}));
 await selectSchool(2);await visible(text("Aucune option disponible.").first());assert.ok(await pick("Dossier à superviser").isDisabled());await absent("Ouvrir le périmètre pédagogique");
 await selectSchool();
 await pick("Année, classe, période et professeur principal").selectOption(id(3));
 await pick("Élève inscrit dans la classe").selectOption(id(9));await pick("Approbateur pédagogique").selectOption(id(10));
 await confirm("Ouvrir le périmètre pédagogique","QA création pédagogique",{cancel:true});await checkWrites([]);
 await confirm("Ouvrir le périmètre pédagogique","QA création pédagogique",{days:true});await after();
 await stateText("En préparation pédagogique");await absent("Attribuer et ouvrir le circuit");
 assert.equal((await audit()).scope.caseId,null);assert.equal((await audit()).writes[0].body.p_days,7);
 await checkWrites(["open_scope"]);await snapshot("01-perimetre-ouvert");
 console.log("PASS F3-B actual React scope opening, explicit confirmation, school isolation and no automatic case/circuit");

 await choose("simplified");await selectSchool();
 await page.getByRole("searchbox",{name:"Rechercher un dossier"}).fill("inexistant");
 assert.ok(await pick("Dossier à superviser").isDisabled());await page.getByRole("searchbox",{name:"Rechercher un dossier"}).fill("eleve");
 await selectScope();await stateText("Dossier approuvé");await visible(page.getByRole("region",{name:"État du circuit"}).getByText("R1 / V3",{exact:true}));
 await visible(text("En mode simplifié, l’approbateur assume également l’autorisation et la publication."));
 await confirm("Attribuer et ouvrir le circuit","QA circuit simplifié",{days:true});await after();await stateText("Circuit ouvert");
 let a=await audit();assert.equal(a.circuit.approverId,a.circuit.authorizerId);assert.equal(a.circuit.approverId,a.circuit.publisherId);
 await pick("Destinataire éligible").selectOption(id(17));await confirm("Autoriser cet accès familial","QA accès du parent",{days:true});await after();await visible(text("Parent fictif · Parent"));
 await pick("Destinataire éligible").selectOption(id(9));await confirm("Autoriser cet accès familial","QA accès de l'élève",{days:true});await after();await visible(text("Élève fictif · Élève"));
 const parent=page.locator("div.rounded-xl.border.border-slate-200.p-3").filter({has:text("Parent fictif · Parent")});
 await parent.getByRole("button",{name:"Révoquer l’autorisation",exact:true}).click();
 await page.getByRole("textbox",{name:/Motif obligatoire/}).fill("QA révocation du parent");await button("Confirmer").click();await after();
 assert.ok((await audit()).grants.find(g=>g.recipientId===id(17)).revokedAt);
 await absent("Clôturer le périmètre");await snapshot("02-circuit-simple-famille");
 await confirm("Abandonner le circuit","QA abandon explicite");await after();await stateText("Circuit abandonné");assert.equal(await pick("Destinataire éligible").count(),0);
 await confirm("Clôturer le périmètre","QA clôture explicite");await after();await stateText("Périmètre clôturé");await absent("Clôturer le périmètre");
 await checkWrites(["bind_open","family_grant","family_grant","family_revoke","abandon","close_scope"]);await snapshot("03-abandon-cloture");
 console.log("PASS F3-B simplified circuit, separate family grants, revocation, explicit abandonment then closure");

 await choose("advanced");await selectSchool();await selectScope();await stateText("Dossier approuvé");await visible(page.getByRole("region",{name:"État du circuit"}).getByText("R2 / V6",{exact:true}));
 const authorizer=pick("Responsable des autorisations"),publisher=pick("Responsable de la publication");
 await visible(authorizer);assert.ok(await publisher.isDisabled());
 await authorizer.selectOption(id(20));assert.equal(await publisher.locator('option[value="'+id(20)+'"]').count(),0);
 await publisher.selectOption(id(21));await snapshot("04-advanced-roster");
 await confirm("Attribuer et ouvrir le circuit","QA séparation des responsabilités",{days:true});await after();await stateText("Circuit ouvert");
 a=await audit();assert.equal(new Set([a.circuit.approverId,a.circuit.authorizerId,a.circuit.publisherId]).size,3);assert.equal(a.writes[0].body.p_case_version,6);
 await checkWrites(["bind_open"]);
 console.log("PASS F3-B advanced R2 distinct actor selection and exact revision");

 await page.setViewportSize({width:390,height:844});
 await choose("reopened");await selectSchool();await selectScope();await stateText("Correction autorisée · R1");
 await visible(page.getByText(/Réouvertures enregistrées : 1/));await absent("Attribuer et ouvrir le circuit");assert.equal(await pick("Destinataire éligible").count(),0);
 await absent("Retrait d’urgence");await absent("Autoriser une correction");await checkWrites([]);await snapshot("05-reouverture-mobile");
 await choose("suspended");await selectSchool();await selectScope();await stateText("Spécimen publié");
 await absent("Ouvrir le périmètre pédagogique");await absent("Attribuer et ouvrir le circuit");assert.equal(await pick("Destinataire éligible").count(),0);await absent("Clôturer le périmètre");
 await visible(button("Révoquer l’autorisation"));await visible(button("Retrait d’urgence"));await snapshot("06-suspendu-mobile");
 await confirm("Retrait d’urgence","QA retrait explicite suspendu");await after();await stateText("Spécimen retiré");await absent("Clôturer le périmètre");await absent("Retrait d’urgence");await checkWrites(["emergency_withdraw"]);
 await snapshot("07-retrait-mobile");
 console.log("PASS F3-B reopened supervision, no reopening action for Super Admin, suspended school emergency withdrawal");

 await page.setViewportSize({width:1280,height:900});
 await choose("stale");await selectSchool();await selectScope();await stateText("Circuit ouvert");
 await button("Abandonner le circuit").click();await page.getByRole("textbox",{name:/Motif obligatoire/}).fill("QA décision devenue obsolète");
 await button("Simuler un événement concurrent").click();await button("Confirmer").click();
 await visible(page.getByRole("alert").filter({hasText:"La configuration ou les droits ont changé"}));await checkWrites([]);await selectScope();await stateText("Spécimen publié");await absent("Abandonner le circuit");await snapshot("08-decision-obsolete");
 console.log("PASS F3-B stale decision denied and re-read without retry");

 await choose("config");await visible(page.getByRole("heading",{name:"Configuration de la publication des bulletins"}));
 const save=button("Enregistrer le mode de publication"),reason=page.getByRole("textbox",{name:"Motif de la décision"});
 await visible(save);await page.locator('input[name="r25-mode"][value="advanced"]').check();assert.ok(await save.isDisabled());await reason.fill("QA configuration initiale");await save.click();await button("Annuler").click();await checkWrites([]);
 await save.click();await button("Confirmer la décision").click();await visible(text("Version 1 · Mode avancé"));
 assert.equal((await audit()).config.mode,"advanced");await checkWrites(["configure"]);await snapshot("09-configuration");
 await choose("simplified");await visible(page.getByRole("heading",{name:"Habilitations des bulletins"}));await page.getByRole("link",{name:/Configuration des modes de publication/}).click();
 await visible(save);await page.locator('input[name="r25-mode"][value="advanced"]').check();await reason.fill("QA modification bloquée");await save.click();await button("Confirmer la décision").click();await visible(page.getByRole("alert").filter({hasText:"Un circuit est encore ouvert"}));await checkWrites([]);assert.equal((await audit()).config.mode,"simplified");
 console.log("PASS F3-B initial mode configuration, history, confirmation and active scope fence");

 for(const actor of ["schoolAdmin","teacher","demo"]){await pick("Acteur de test").selectOption(actor);await visible(text("Accès au laboratoire refusé pour cet acteur."));assert.equal(await page.getByRole("heading",{name:"Habilitations des bulletins"}).count(),0);await checkWrites([]);}
 await pick("Acteur de test").selectOption("admin");await visible(page.getByRole("heading",{name:"Habilitations des bulletins"}));
 await page.reload();await visible(page.getByRole("heading",{name:"Habilitations des bulletins"}));await checkWrites([]);
 assert.deepEqual(await page.evaluate(()=>[localStorage.length,sessionStorage.length]),[0,0]);
 assert.deepEqual(external,[],"External requests forbidden");assert.deepEqual(errors,[],"Unexpected page errors");
 console.log("PASS R25 F3-B SUPER ADMIN BROWSER: actual components and local-only synthetic transport, role gating, decision controls, exact tuples, responsive, no persistence or external requests");
}finally{if(browser)await browser.close();child.kill();if(logs.includes("error")||logs.includes("Error"))console.log(logs.slice(-4000));}
