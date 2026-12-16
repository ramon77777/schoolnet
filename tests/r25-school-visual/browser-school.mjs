// F3-C real Chromium UI; authorization and bytes are synthetic fixtures.
import assert from "node:assert/strict";
import {spawn} from "node:child_process";
import {mkdir,readFile} from "node:fs/promises";
import {join} from "node:path";
import {pathToFileURL} from "node:url";
assert.equal(process.env.CI,"true");
assert.match(await readFile("src/features/official-documents/lib/r25PublicationRelease.ts","utf8"),/SCHOOLNET_R25_RELEASED: boolean = false/);
const {chromium}=await import(pathToFileURL(join(process.env.RUNNER_TEMP,"schoolnet-visual-tools/node_modules/playwright/index.mjs")).href);
const origin="http://127.0.0.1:5178",artifacts=join(process.env.RUNNER_TEMP,"schoolnet-r25-school-visual");
await mkdir(artifacts,{recursive:true});
const child=spawn(process.execPath,["node_modules/vite/bin/vite.js","--config","tests/r25-school-visual/vite.config.mjs"],{stdio:["ignore","pipe","pipe"]});
let logs="";child.stdout.on("data",c=>logs+=c);child.stderr.on("data",c=>logs+=c);
let browser;
try{
 for(let i=0;i<80;i++){if(child.exitCode!==null)throw Error("Vite exited");try{if((await fetch(origin)).ok)break;}catch{}if(i===79)throw Error("Vite unavailable");await new Promise(r=>setTimeout(r,250));}
 browser=await chromium.launch({executablePath:process.env.SCHOOLNET_CHROME_PATH,args:["--no-sandbox"]});
 const context=await browser.newContext({viewport:{width:1280,height:900},serviceWorkers:"block",acceptDownloads:true});
 const external=[],errors=[],internal=new Map();
 // Chromium's built-in PDF viewer opens non-network URLs with opaque
 // origins (data:, chrome-extension:, chrome:). Do not confuse them with
 // external HTTP(S), or permit arbitrary opaque/file/extension URLs.
 const pdfExtension="mhjfbmdgcfjbbpaeojofohoefgiehjai";
 const classify=url=>{
  if(url.protocol==="http:"||url.protocol==="https:")return url.origin===origin?"loopback":"forbidden";
  if(url.protocol==="blob:")return url.origin===origin?"local-blob":"forbidden";
  if(url.protocol==="data:")return "inline-data";
  if(url.protocol==="about:"&&url.pathname==="blank")return "blank";
  if(url.protocol==="chrome-extension:"&&url.hostname===pdfExtension)return "chromium-pdf";
  if(url.protocol==="chrome:"&&["resources","theme","pdf","pdf-viewer"].includes(url.hostname))return "chromium-resource";
  if(url.protocol==="chrome-untrusted:"&&["pdf","pdf-viewer"].includes(url.hostname))return "chromium-pdf";
  return "forbidden";
 };
 for(const u of ["https://schoolnet.invalid/","http://127.0.0.1:5179/","file:///etc/passwd","blob:https://schoolnet.invalid/fake","chrome-extension://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/index.html"])assert.equal(classify(new URL(u)),"forbidden");
 assert.equal(classify(new URL(origin+"/")),"loopback");assert.equal(classify(new URL("data:application/pdf,local")),"inline-data");
 await context.route("**/*",route=>{
  const url=new URL(route.request().url()),kind=classify(url);
  if(kind==="forbidden"){const info={protocol:url.protocol,host:url.host,origin:url.origin,resource:route.request().resourceType()};external.push(info);console.log("F3-C blocked request: "+JSON.stringify(info));return route.abort();}
  if(kind!=="loopback")internal.set(kind,(internal.get(kind)??0)+1);
  return route.continue();
 });
 // Observe the native object URL lifecycle in this synthetic browser only.
 // Reading the actual Blob directly avoids fetch(blob:), which the strict
 // connect-src 'self' laboratory policy may reject. No CSP relaxation.
 await context.addInitScript(({expectedOrigin})=>{
  if(location.origin!==expectedOrigin)return;
  const originals={create:URL.createObjectURL,revoke:URL.revokeObjectURL},blobs=new Map();
  URL.createObjectURL=function(value){
   const url=originals.create.call(URL,value);
   if(value instanceof Blob&&value.type==="application/pdf")blobs.set(url,value);
   return url;
  };
  URL.revokeObjectURL=function(url){const result=originals.revoke.call(URL,url);blobs.delete(String(url));return result;};
  Object.defineProperty(window,"__r25InspectLocalPdf",{value:async url=>{
   const blob=blobs.get(url);if(!blob)return null;
   const buf=new Uint8Array(await blob.arrayBuffer());
   const sha256=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",buf)),n=>n.toString(16).padStart(2,"0")).join("");
   return {type:blob.type,length:buf.length,sha256,header:new TextDecoder().decode(buf.slice(0,5)),tail:new TextDecoder().decode(buf.slice(-16))};
  },writable:false,configurable:false});
 },{expectedOrigin:origin});
 const page=await context.newPage();page.on("pageerror",e=>errors.push(e.message));
 const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0");
 const button=name=>page.getByRole("button",{name,exact:true}),txt=value=>page.getByText(value,{exact:true});
 const pick=label=>page.locator("label").filter({hasText:new RegExp("^"+label)}).locator("select");
 const visible=async loc=>loc.waitFor({state:"visible",timeout:15000});
 const head=name=>page.getByRole("heading",{name,level:1,exact:true});
 const audit=()=>page.evaluate(()=>window.__r25SchoolAudit());
 const writes=async expected=>assert.deepEqual((await audit()).writes.map(w=>w.endpoint),expected);
 const actor=async key=>pick("Acteur de test").selectOption(key);
 const scenario=async key=>pick("Scénario de recette").selectOption(key);
 const controls=()=>page.getByRole("region",{name:"Contrôles de publication"});
 const status=async s=>visible(controls().getByText(s,{exact:true}));
 const pedStatus=async s=>visible(page.locator("section").filter({has:page.getByRole("heading",{name:"État du dossier",exact:true})}).getByText(s,{exact:true}));
 const absent=async name=>assert.equal(await button(name).count(),0,"Unexpected action "+name);
 const actions=["Publier le bulletin","Autoriser la publication","Demander la publication","Finaliser la publication","Annuler l’autorisation","Retirer le bulletin"];
 const allowed=async names=>{for(const name of actions){if(names.includes(name))await visible(controls().getByRole("button",{name,exact:true}));else await absent(name);}};
 const list=()=>page.getByRole("region",{name:"Dossiers attribués"});
 const operator=async(revision=1)=>{
  await visible(head("Publication des bulletins"));
  const entry=list().getByRole("button").filter({hasText:new RegExp(" · R"+revision+"$")});await entry.click();await visible(controls());
 };
 const pedagogy=async()=>{
  await visible(head("Approbation pédagogique"));
  await pick("Sélectionner un établissement actif").selectOption(id(1));
  await page.getByRole("region",{name:"Dossiers pédagogiques attribués"}).getByRole("button").filter({hasText:"Élève fictif"}).click();
  await visible(page.getByText(/Projection figée · R2/).first());
 };
 const snap=async name=>{assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+1),"Horizontal overflow "+name);await page.screenshot({path:join(artifacts,name+".png"),fullPage:true});};
 async function opDecision(name,{reason=null,cancel=false}={}){
  await button(name).click();const review=page.getByRole("region",{name:"Confirmation de la décision"});
  await visible(review);const confirm=review.getByRole("button",{name:"Confirmer la décision"});
  if(reason!==null){const field=review.getByRole("textbox",{name:/Motif obligatoire/});assert.ok(await confirm.isDisabled());await field.fill("abc");assert.ok(await confirm.isDisabled());await field.fill(reason);}
  if(cancel){await review.getByRole("button",{name:"Revenir au dossier"}).click();assert.equal(await review.count(),0);return;}
  assert.ok(await confirm.isEnabled());await confirm.click();
 }
 async function confirmPed({cancel=false}={}){
  const review=page.getByRole("region",{name:"Confirmation de la décision"});await visible(review);
  const confirm=review.getByRole("button",{name:"Confirmer la décision"});assert.ok(await confirm.isDisabled());
  if(cancel){await review.getByRole("button",{name:"Annuler"}).click();assert.equal(await review.count(),0);return;}
  await review.getByRole("checkbox").check();assert.ok(await confirm.isEnabled());await confirm.click();
  await visible(txt("Décision enregistrée. Les contrôles du dossier sont actualisés."));
 }
 async function preparePdf(name){
  const section=page.getByRole("region",{name:"Préparation du bulletin et visa"});
  await visible(section);
  const verify=section.getByRole("button",{name:/^(Vérifier l’accès à la préparation|Relire la préparation)$/});
  await verify.click();await section.getByRole("button",{name:"Générer le bulletin PDF"}).click();
  await visible(txt("PDF enregistré et vérifié. Le visa reste une décision distincte."));
  await verify.click();await visible(section.getByText("PDF enregistré",{exact:true}));
  const visa=section.getByRole("button",{name:"Enregistrer le visa administratif"});await visible(visa);assert.ok(await visa.isDisabled());
  await section.getByRole("button",{name:"Consulter le bulletin PDF"}).click();
  await visible(section.getByText("Fichier original vérifié · aperçu temporaire",{exact:true}));
  const checked=section.getByRole("checkbox");assert.ok(await checked.isDisabled());assert.ok(await visa.isDisabled());
  const link=section.getByRole("link",{name:"Ouvrir le PDF dans un nouvel onglet"}),href=await link.getAttribute("href");
  assert.ok(href);assert.equal(classify(new URL(href)),"local-blob");
  // Independently read the actual temporary Blob before the real click;
  // the PDF viewer may use its own internal non-network resources.
  const localPdf=await page.evaluate(url=>window.__r25InspectLocalPdf(url),href);
  assert.ok(localPdf,"The preview link must refer to the PDF Blob created by the actual component");
  assert.equal(localPdf.type,"application/pdf");assert.ok(localPdf.length>=500);assert.match(localPdf.sha256,/^[0-9a-f]{64}$/);assert.equal(localPdf.header,"%PDF-");assert.ok(localPdf.tail.includes("%%EOF"));
  const [popup]=await Promise.all([context.waitForEvent("page",{timeout:15000}),link.click()]);
  await checked.check();assert.ok(await visa.isEnabled());await snap(name);
  assert.ok(!popup.isClosed(),"PDF consultation tab opened");
  await visa.click();await visible(txt("Visa administratif enregistré. La publication exige des décisions distinctes dans le circuit habilité."));
  for(const p of context.pages())if(p!==page)await p.close();
  const proof=await audit();assert.ok(proof.pdf.visaId);
  const decision=proof.writes.at(-1);assert.equal(decision.endpoint,"visa");
  assert.equal(decision.body.sha256,localPdf.sha256);assert.equal(decision.body.bytes,localPdf.length);
  assert.equal(await page.evaluate(url=>window.__r25InspectLocalPdf(url),href),null,"Preview URL must be revoked after the visa");
 }
 await page.goto(origin);await operator();
 await status("Dossier lié");await allowed([]);await preparePdf("01-pdf-visa-R1");await status("Dossier lié");await allowed(["Publier le bulletin"]);
 await writes(["prepare","visa"]);await opDecision("Publier le bulletin",{cancel:true});await writes(["prepare","visa"]);
 await opDecision("Publier le bulletin");await status("Spécimen publié");await allowed(["Retirer le bulletin"]);
 assert.equal((await audit()).writes.at(-1).kind,"edge");await snap("02-publication-simplifiee");
 await opDecision("Retirer le bulletin",{reason:"QA retrait explicite"});await status("Spécimen retiré");await allowed([]);
 await writes(["prepare","visa","publish","withdraw"]);await snap("03-retrait-R1");
 console.log("PASS F3-C simplified R1 PDF preview, explicit visa, single publication, withdrawal and immutable terminal UI");

 await scenario("advanced");await actor("approver");await operator(1);await status("Spécimen retiré");await allowed([]);
 await page.getByRole("searchbox",{name:"Rechercher sur cette page"}).fill("eleve R2");
 assert.equal(await list().getByRole("button").filter({hasText:/ · R1$/}).count(),0);
 await operator(2);await status("Dossier lié");await allowed([]);
 await visible(txt("Espace pédagogique"));assert.equal(await page.getByRole("region",{name:"Préparation du bulletin et visa"}).count(),0);
 await actor("other");await visible(page.getByText(/Aucun dossier attribué sur cette page/));await writes([]);
 await actor("authorizer");await operator(2);await allowed(["Autoriser la publication"]);
 await opDecision("Autoriser la publication");await status("Autorisation enregistrée");await allowed(["Annuler l’autorisation"]);
 await opDecision("Annuler l’autorisation",{reason:"QA annulation explicite"});await status("Autorisation annulée");await allowed(["Autoriser la publication"]);
 await opDecision("Autoriser la publication");await status("Autorisation enregistrée");await snap("04-autorisateur-R2");
 await actor("publisher");await operator(2);await allowed(["Demander la publication"]);await opDecision("Demander la publication");await status("Publication demandée");await allowed([]);
 await actor("approver");await operator(2);await allowed(["Finaliser la publication"]);await snap("05-finalisation-R2");await opDecision("Finaliser la publication");await status("Spécimen publié");await allowed([]);
 await actor("publisher");await operator(2);await allowed(["Retirer le bulletin"]);await opDecision("Retirer le bulletin",{reason:"QA retrait de R2"});await status("Spécimen retiré");await allowed([]);
 await writes(["authorize","cancel","authorize","request","finalize","withdraw"]);
 assert.equal((await audit()).writes.find(w=>w.endpoint==="finalize").body.caseVersion,6);
 console.log("PASS F3-C advanced R2 three distinct actors, old R1 read-only, cancellation and exact revised circuit");

 await page.getByRole("link",{name:/Mode de publication/}).click();await visible(head("Mode de publication de mon établissement"));
 await visible(page.getByText(/Consultation uniquement/));await absent("Enregistrer le mode de publication");assert.equal(await page.locator('input[name="r25-mode"]').count(),0);
 await snap("06-mode-consultation");

 await scenario("stale");await actor("approver");await operator();await button("Publier le bulletin").click();
 await button("Simuler un événement concurrent").click();await button("Confirmer la décision").click();
 await visible(page.getByRole("alert").filter({hasText:"La configuration ou les droits ont changé"}));await status("Spécimen publié");await writes([]);
 await scenario("uncertain");await operator();await opDecision("Publier le bulletin");
 await visible(page.getByRole("alert").filter({hasText:"Résultat non confirmé"}));await status("Spécimen publié");await writes(["publish"]);await absent("Publier le bulletin");
 await button("Relire l’état").click();await status("Spécimen publié");await writes(["publish"]);
 console.log("PASS F3-C stale state rejected, uncertain mutation re-read without automatic retry");

 await scenario("ped-review");await pedagogy();await visible(button("Approuver la révision"));
 await pick("Version à consulter").selectOption("1");await visible(page.getByText("Version historique · R1",{exact:true}));await absent("Approuver la révision");await writes([]);
 await pick("Version à consulter").selectOption("");await button("Approuver la révision").click();await confirmPed({cancel:true});await writes([]);
 await button("Approuver la révision").click();await confirmPed();await pedStatus("Bulletin approuvé · R2");
 await writes(["revision_approve"]);await absent("Publier le bulletin");await preparePdf("07-pdf-visa-R2");await writes(["revision_approve","prepare","visa"]);
 console.log("PASS F3-C revision approval, historical read-only and distinct R2 PDF/visa in pedagogical workspace");

 await scenario("ped-stale");await pedagogy();await visible(page.getByText(/La source actuelle ne correspond plus/));await absent("Approuver la révision");
 await page.getByRole("textbox",{name:"Motif obligatoire",exact:true}).fill("QA correction motivée");await button("Préparer la demande de correction").click();await confirmPed();await pedStatus("Correction demandée · R2");await writes(["revision_decide"]);assert.equal((await audit()).writes[0].body.p_action,"correction_requested");
 await scenario("ped-refusal");await pedagogy();await pick("Décision").selectOption("approval_refused");
 const why=page.getByRole("textbox",{name:"Motif obligatoire",exact:true});await why.fill("abc");assert.ok(await button("Préparer le refus").isDisabled());await why.fill("QA refus motivé");await button("Préparer le refus").click();await confirmPed();await pedStatus("Refusé · R2");await writes(["revision_decide"]);assert.equal((await audit()).writes[0].body.p_action,"approval_refused");
 console.log("PASS F3-C obsolete source blocks approval; correction and refusal require exact motivated decisions");

 await page.setViewportSize({width:390,height:844});
 await scenario("ped-published");await pedagogy();await visible(page.getByText(/Un retrait explicite est obligatoire/));await absent("Autoriser une correction");await writes([]);
 await scenario("ped-abandon");await pedagogy();await visible(page.getByText(/Le circuit de publication doit être abandonné/));await absent("Autoriser une correction");await writes([]);
 await scenario("ped-reopen");await pedagogy();await visible(button("Autoriser une correction"));const reopen=page.getByRole("textbox",{name:"Motif obligatoire de réouverture"});
 await reopen.fill("abc");assert.ok(await button("Autoriser une correction").isDisabled());await reopen.fill("QA réouverture motivée après retrait");await button("Autoriser une correction").click();await confirmPed();await visible(page.getByText(/Autorisation enregistrée. R2 reste figée/));await absent("Autoriser une correction");
 assert.equal(await page.getByRole("region",{name:"Préparation du bulletin et visa"}).count(),0);
 await visible(page.getByText("QA réouverture motivée après retrait",{exact:true}));await writes(["approval_reopen"]);assert.equal((await audit()).writes[0].body.p_withdrawn,id(202));await snap("08-reouverture-mobile");
 console.log("PASS F3-C reopening denied before terminal circuit, exact withdrawal proof, immutable historical revision, no PDF or duplicate reopening");

 await scenario("simple");
 for(const key of ["teacher","admin","demo"]){await actor(key);await visible(txt("Accès au laboratoire refusé pour cet acteur."));assert.equal(await head("Publication des bulletins").count(),0);await writes([]);}
 await actor("approver");await operator();await snap("09-mobile-publication");
 await page.reload();await operator();await writes([]);
 assert.deepEqual(await page.evaluate(()=>[localStorage.length,sessionStorage.length]),[0,0]);
 console.log("F3-C non-network resource classifications: "+JSON.stringify(Object.fromEntries(internal)));
 assert.deepEqual(external,[],"External requests forbidden");assert.deepEqual(errors,[],"Unexpected page errors");
 console.log("PASS R25 F3-C SCHOOL ADMIN BROWSER: actual React UI, synthetic local transport, responsive, roles, no external requests, no persistence");
}finally{if(browser)await browser.close();child.kill();if(logs.includes("error")||logs.includes("Error"))console.log(logs.slice(-4000));}
