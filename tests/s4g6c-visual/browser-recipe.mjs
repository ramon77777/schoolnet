// Browser-only CI, actual React components + synthetic transport. Never call hosted URLs.
import assert from "node:assert/strict";
import {spawn} from "node:child_process";
import {mkdir,readFile} from "node:fs/promises";
import {join} from "node:path";
import {pathToFileURL} from "node:url";
import {createHash} from "node:crypto";
assert.equal(process.env.CI,"true");
const {chromium}=await import(pathToFileURL(join(process.env.RUNNER_TEMP,"schoolnet-visual-tools/node_modules/playwright/index.mjs")).href);
const origin="http://127.0.0.1:5176";
const artifacts=join(process.env.RUNNER_TEMP,"schoolnet-publication-visual");
await mkdir(artifacts,{recursive:true});
const child=spawn(process.execPath,["node_modules/vite/bin/vite.js","--config","tests/s4g6c-visual/vite.config.mjs"],{stdio:["ignore","pipe","pipe"]});
let logs="";child.stdout.on("data",c=>logs+=c);child.stderr.on("data",c=>logs+=c);
let browser;
try{
 for(let i=0;i<80;i++){if(child.exitCode!==null)throw Error("Vite exited");try{const r=await fetch(origin);if(r.ok)break;}catch{}if(i===79)throw Error("Vite unavailable");await new Promise(r=>setTimeout(r,250))}
 browser=await chromium.launch({executablePath:process.env.SCHOOLNET_CHROME_PATH,args:["--no-sandbox"]});
 const context=await browser.newContext({viewport:{width:1280,height:900},acceptDownloads:true,serviceWorkers:"block"});
 const external=[],errors=[];
 await context.route("**/*",route=>{const url=new URL(route.request().url());if(url.origin===origin)return route.continue();external.push(url.origin);return route.abort()});
 const page=await context.newPage();page.on("pageerror",e=>errors.push(e.message));
 const role=page.getByRole("combobox",{name:"Acteur de test"});
 const button=name=>page.getByRole("button",{name,exact:true});
 const visible=async loc=>{await loc.waitFor({state:"visible",timeout:15000})};
 const txt=value=>page.getByText(value,{exact:true});
 const check=async name=>assert.equal(await button(name).count(),0,"unexpected button "+name);
 const choose=async actor=>{await role.selectOption(actor);};
 const absent=async()=>visible(txt("Aucun bulletin de test disponible"));
 const snapshot=async name=>{assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+1),"Horizontal overflow "+name);await page.screenshot({path:join(artifacts,name+".png"),fullPage:true});};
 const decision=async(name,confirmation,reason)=>{
  await button(name).click();const confirm=button(confirmation);
  assert.ok(await confirm.isDisabled(),"Must explicitly confirm");
  if(reason){await page.getByRole("checkbox").check();assert.ok(await confirm.isDisabled(),"Reason required");await page.getByRole("textbox",{name:"Motif obligatoire"}).fill(reason);assert.ok(await confirm.isDisabled(),"Changed reason requires confirmation again")}
  await page.getByRole("checkbox").check();assert.ok(await confirm.isEnabled());await confirm.click();
 };
 const download=async()=>{
  const event=page.waitForEvent("download");await button("Télécharger le bulletin").click();const d=await event;
  assert.equal(d.suggestedFilename(),"SCHOOLNET-Bulletin-specimen-R3.pdf");
  const data=await readFile(await d.path());assert.equal(data.subarray(0,5).toString(),"%PDF-");assert.ok(data.length>=500);
  assert.match(data.toString(),/SPECIMEN FICTIF/);
  return createHash("sha256").update(data).digest("hex");
 };
 await page.goto(origin);await visible(page.getByRole("heading",{name:"Publication des bulletins"}));
 await visible(txt("Non publié"));await check("Autoriser la publication");await check("Demander la publication");await check("Publier le bulletin");
 await snapshot("01-approbateur-desktop");
 await choose("parent");await absent();await choose("student");await absent();
 await choose("authorizer");await visible(button("Autoriser la publication"));await check("Demander la publication");
 await decision("Autoriser la publication","Confirmer : autoriser la publication");await visible(txt("Autorisation de publication enregistrée."));await visible(txt("Non publié"));await snapshot("02-autorisation");
 await choose("publisher");await visible(button("Demander la publication"));await check("Publier le bulletin");
 await decision("Demander la publication","Confirmer : demander la publication");await visible(txt("Demande de publication enregistrée."));await snapshot("03-demande");
 await choose("approver");await visible(button("Publier le bulletin"));await decision("Publier le bulletin","Confirmer : publier le bulletin");await visible(txt("Publication du spécimen enregistrée."));await visible(page.locator("span").filter({hasText:/^Publication enregistrée$/}));await visible(page.getByRole("region",{name:"Étapes de publication"}).getByText("Publication enregistrée",{exact:true}));await snapshot("04-publication");
 await page.setViewportSize({width:390,height:844});
 await choose("parent");await visible(button("Télécharger le bulletin"));await snapshot("05-parent-mobile");const a=await download();
 await choose("student");await visible(button("Télécharger le bulletin"));await snapshot("06-apprenant-mobile");assert.equal(await download(),a);
 for(const actor of ["otherParent","otherStudent"]){await choose(actor);await absent();await check("Télécharger le bulletin")}
 await choose("teacher");await visible(txt("Accès au pilote indisponible."));
 await choose("otherAdmin");await visible(txt("Aucune opération de publication ne vous est actuellement attribuée."));
 await choose("publisher");await visible(button("Retirer la publication"));
 await button("Retirer la publication").click();await snapshot("07-retrait-mobile");await button("Retour").click();
 await decision("Retirer la publication","Confirmer : retirer la publication","Retrait de recette fictive");await visible(txt("Publication retirée."));await visible(txt("Publication retirée"));
 await choose("parent");await absent();await snapshot("08-parent-apres-retrait");await choose("student");await absent();
 await choose("authorizer");await visible(txt("Publication retirée"));await check("Autoriser la publication");await check("Publier le bulletin");
 assert.deepEqual(external,[],"External requests forbidden");assert.deepEqual(errors,[],"Unexpected page errors");
 console.log("PASS: actual UI role boundaries, confirmation, publication, identical synthetic PDF downloads, withdrawal, mobile overflow and zero external requests.");
 // Reload resets synthetic data only; no application storage.
 await page.reload();await visible(txt("Non publié"));
 assert.deepEqual(await page.evaluate(()=>[localStorage.length,sessionStorage.length]),[0,0]);
 console.log("PASS: reset and no persistent browser state.");
}finally{if(browser)await browser.close();child.kill();if(logs.includes("error")||logs.includes("Error"))console.log(logs.slice(-3000))}
