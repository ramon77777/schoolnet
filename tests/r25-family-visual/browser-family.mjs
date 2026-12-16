// F3-E actual family React page and real Chromium downloads, synthetic bytes.
import assert from "node:assert/strict";
import {spawn} from "node:child_process";
import {mkdir,readFile} from "node:fs/promises";
import {join} from "node:path";
import {pathToFileURL} from "node:url";
import {pdfBytes,sha256,accounts} from "./family-state.mjs";
assert.equal(process.env.CI,"true");
assert.match(await readFile("src/features/official-documents/lib/r25PublicationRelease.ts","utf8"),/SCHOOLNET_R25_RELEASED: boolean = false/);
const {chromium}=await import(pathToFileURL(join(process.env.RUNNER_TEMP,"schoolnet-visual-tools/node_modules/playwright/index.mjs")).href);
const origin="http://127.0.0.1:5180",artifacts=join(process.env.RUNNER_TEMP,"schoolnet-r25-family-visual");
await mkdir(artifacts,{recursive:true});
const child=spawn(process.execPath,["node_modules/vite/bin/vite.js","--config","tests/r25-family-visual/vite.config.mjs"],{stdio:["ignore","pipe","pipe"]});
let logs="";child.stdout.on("data",c=>logs+=c);child.stderr.on("data",c=>logs+=c);
let browser;
try{
 for(let i=0;i<80;i++){if(child.exitCode!==null)throw Error("Vite exited");try{if((await fetch(origin)).ok)break;}catch{}if(i===79)throw Error("Vite unavailable");await new Promise(r=>setTimeout(r,250));}
 browser=await chromium.launch({executablePath:process.env.SCHOOLNET_CHROME_PATH,args:["--no-sandbox"]});
 const context=await browser.newContext({viewport:{width:1280,height:900},serviceWorkers:"block",acceptDownloads:true});
 const external=[],errors=[],downloads=[];
 await context.route("**/*",route=>{
  const url=new URL(route.request().url());
  if(url.origin===origin&&["http:","https:","blob:"].includes(url.protocol))return route.continue();
  if(url.protocol==="data:")return route.continue();
  external.push({protocol:url.protocol,host:url.host,origin:url.origin});return route.abort();
 });
 // Observe actual temporary PDF URLs without fetching through the CSP.
 await context.addInitScript(({expectedOrigin})=>{
  if(location.origin!==expectedOrigin)return;
  const create=URL.createObjectURL,revoke=URL.revokeObjectURL,owned=new Set();
  URL.createObjectURL=function(value){const url=create.call(URL,value);if(value instanceof Blob&&value.type==="application/pdf")owned.add(url);return url;};
  URL.revokeObjectURL=function(url){const result=revoke.call(URL,url);owned.delete(String(url));return result;};
  Object.defineProperty(window,"__r25FamilyOwned",{value:()=>[...owned],writable:false,configurable:false});
 },{expectedOrigin:origin});
 const page=await context.newPage();page.on("pageerror",e=>errors.push(e.message));page.on("download",d=>downloads.push(d));
 const button=name=>page.getByRole("button",{name,exact:true}),txt=value=>page.getByText(value,{exact:true});
 const pick=label=>page.locator("label").filter({hasText:new RegExp("^"+label)}).locator("select");
 const visible=async loc=>loc.waitFor({state:"visible",timeout:15000});
 const audit=()=>page.evaluate(()=>window.__r25FamilyAudit());
 const owned=()=>page.evaluate(()=>window.__r25FamilyOwned());
 const count=async n=>{await visible(page.getByRole("heading",{name:"Bulletins disponibles ("+n+")",exact:true}));if(n===0)await visible(txt("Aucun bulletin de test disponible"));};
 const doc=(key,revision)=>button("Télécharger le bulletin R"+revision+" · Élève fictif "+key+" · Trimestre 1");
 const absent=async(key,revision)=>assert.equal(await doc(key,revision).count(),0,"Unexpected bulletin "+key+" R"+revision);
 const actor=async(key,n)=>{await pick("Acteur de test").selectOption(key);if(n!==undefined)await count(n);};
 const scenario=async(key,n)=>{await pick("Scénario de recette").selectOption(key);if(n!==undefined)await count(n);};
 const externalEvent=async key=>{await pick("Événement externe de test").selectOption(key);await button("Simuler l’événement externe").click();await visible(txt("Événement fictif enregistré."));};
 const refresh=async n=>{const before=(await audit()).reads.length;await button("Actualiser").click();await page.waitForFunction(x=>window.__r25FamilyAudit().reads.length>x,before);await count(n);};
 const focusRefresh=async n=>{const before=(await audit()).reads.length;await page.evaluate(()=>window.dispatchEvent(new Event("focus")));await page.waitForFunction(x=>window.__r25FamilyAudit().reads.length>x,before);await count(n);};
 const snap=async name=>{assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+1),"Horizontal overflow "+name);await page.screenshot({path:join(artifacts,name+".png"),fullPage:true});};
 async function download(key,revision,actorKey){
  const before=downloads.length;
  const [file]=await Promise.all([page.waitForEvent("download",{timeout:15000}),doc(key,revision).click()]);
  assert.equal(file.suggestedFilename(),"SCHOOLNET-Bulletin-specimen-R"+revision+".pdf");
  assert.equal(await file.failure(),null);
  const actual=new Uint8Array(await readFile(await file.path())),expected=pdfBytes(key,revision);
  assert.deepEqual(actual,expected);assert.equal(await sha256(actual),await sha256(expected));
  const last=(await audit()).delivered.at(-1);assert.equal(last.actor,accounts[actorKey].id);assert.equal(last.revision,revision);assert.equal(last.sha256,await sha256(actual));assert.equal(last.bytes,actual.length);
  assert.equal(downloads.length,before+1);await visible(txt("Téléchargement du spécimen R"+revision+" lancé. Le fichier a été vérifié."));
 }
 const noDownload=async(before,attempts)=>{assert.equal(downloads.length,before);const a=await audit();assert.equal(a.delivered.length,0);assert.equal(a.attempts.length,attempts);assert.deepEqual(await owned(),[]);};
 async function denied(key,revision,message){
  const before=downloads.length;await doc(key,revision).click();await visible(page.getByRole("alert").filter({hasText:message}));await noDownload(before,1);
 }
 await page.goto(origin);await visible(page.getByRole("heading",{name:"Bulletins de mes enfants",level:1,exact:true}));await count(2);
 await visible(doc("A",1));await visible(doc("B",2));await absent("A",2);await absent("C",1);
 await visible(page.getByText(/Un retrait bloque les nouveaux téléchargements, mais ne supprime pas les copies déjà enregistrées/));
 const search=page.getByRole("searchbox",{name:"Rechercher un bulletin",exact:true});
 await search.fill("eleve fictif B R2");await visible(doc("B",2));await absent("A",1);
 await search.fill("inexistant");await visible(txt("Aucun résultat pour cette recherche."));await absent("B",2);
 await search.fill("");await snap("01-parent-deux-enfants");await download("A",1,"parent");assert.equal((await owned()).length,1);
 await actor("student",1);await visible(page.getByRole("heading",{name:"Mes bulletins publiés",level:1,exact:true}));await absent("B",2);assert.deepEqual(await owned(),[]);
 await download("A",1,"student");await snap("02-eleve-R1");
 await actor("sibling",1);await absent("A",1);await download("B",2,"sibling");
 await actor("unrelated",0);await actor("otherStudent",0);await actor("parent",2);
 console.log("PASS F3-E parent multi-child, student isolation, search, exact native PDF download and temporary URL cleanup");

 await externalEvent("withdraw-R1");await focusRefresh(1);await absent("A",1);await visible(doc("B",2));
 await externalEvent("publish-R2");await refresh(1);await absent("A",2);
 await actor("student",0);await actor("parent",1);
 await externalEvent("grant-parent-R2");await refresh(2);await absent("A",1);await download("A",2,"parent");
 await actor("student",0);await externalEvent("grant-student-R2");await refresh(1);await download("A",2,"student");await absent("A",1);
 await actor("parent",2);await externalEvent("revoke-parent-R2");await refresh(1);await absent("A",2);
 await actor("student",1);await visible(doc("A",2));await externalEvent("withdraw-R2");await refresh(0);
 await externalEvent("publish-R3");await refresh(0);await externalEvent("grant-student-R3");await refresh(1);await download("A",3,"student");
 await actor("parent",1);await absent("A",3);await externalEvent("grant-parent-R3");await refresh(2);
 await page.setViewportSize({width:390,height:844});await snap("03-parent-R3-mobile");await download("A",3,"parent");await absent("A",1);await absent("A",2);
 console.log("PASS F3-E R1 withdrawal, R2 and R3 republication, explicit independent grants and revoked parent without affecting student");

 for(const key of ["empty","expired","suspended"]){await scenario(key,0);await actor("student",0);await actor("parent",0);}
 await scenario("broken-link",0);await actor("student",1);await visible(doc("A",1));await actor("parent",0);
 await snap("04-lien-familial-rompu");
 await scenario("limit",1);await visible(doc("A",50));await absent("A",49);await download("A",50,"parent");await snap("05-R50-mobile");
 await scenario("invalid-list");await visible(page.getByRole("alert").filter({hasText:"Opération non confirmée"}));await absent("A",1);await absent("B",2);assert.deepEqual(await owned(),[]);
 console.log("PASS F3-E empty expired suspended broken link invalid manifest list and R50 boundary");

 await page.setViewportSize({width:1280,height:900});
 await scenario("corrupt",2);await denied("A",1,"Opération non confirmée");await snap("06-pdf-corrompu");
 await scenario("changed-proof",2);await denied("A",1,"La configuration ou les droits ont changé");
 await scenario("race",2);let before=downloads.length;await doc("A",1).click();
 await page.waitForFunction(()=>window.__r25FamilyAudit().waiting);
 await visible(txt("Vérification en cours…"));assert.ok(await doc("A",1).isDisabled());assert.ok(await doc("B",2).isDisabled());assert.ok(await button("Actualiser").isDisabled());
 await externalEvent("race-revoke");await visible(page.getByRole("alert").filter({hasText:"Ce bulletin n’est plus disponible pour votre compte."}));await count(1);await absent("A",1);await noDownload(before,1);await snap("07-revocation-pendant-lecture");
 await actor("student",1);await visible(doc("A",1));assert.equal((await audit()).attempts.length,1);
 console.log("PASS F3-E corrupt bytes, changed proof and concurrent revocation fail closed without download or retry");

 await actor("parent",1);await scenario("session-switch",2);before=downloads.length;
 await doc("A",1).click();await page.waitForFunction(()=>window.__r25FamilyAudit().waiting);
 await actor("otherStudent",0);await page.waitForFunction(()=>!window.__r25FamilyAudit().waiting);await noDownload(before,1);
 assert.equal((await audit()).attempts[0].outcome,"SESSION_CHANGED");
 await actor("parent",2);await pick("Route de test").selectOption("student");await visible(txt("Accès au laboratoire refusé pour cet acteur."));await absent("A",1);
 await pick("Route de test").selectOption("parent");await count(2);
 await actor("student",1);await pick("Route de test").selectOption("parent");await visible(txt("Accès au laboratoire refusé pour cet acteur."));await absent("A",1);
 await scenario("lifecycle");
 for(const who of ["admin","schoolAdmin","teacher","demo"]){await actor(who);await visible(txt("Accès au laboratoire refusé pour cet acteur."));assert.equal(await page.getByRole("button",{name:/Télécharger le bulletin/}).count(),0);}
 await actor("parent",2);assert.equal((await audit()).attempts.length,0);await page.reload();await count(2);
 assert.deepEqual(await page.evaluate(()=>[localStorage.length,sessionStorage.length]),[0,0]);assert.deepEqual(await owned(),[]);
 assert.deepEqual(external,[],"External requests forbidden");assert.deepEqual(errors,[],"Unexpected page errors");
 console.log("PASS R25 F3-E FAMILY BROWSER: actual React family page, synthetic local transport, real downloads, account switch abort, mobile, no external requests or persistence");
}finally{if(browser)await browser.close();child.kill();if(logs.includes("error")||logs.includes("Error"))console.log(logs.slice(-4000));}
