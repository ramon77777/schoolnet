import assert from "node:assert/strict";
import {spawn} from "node:child_process";
import {join} from "node:path";
import {pathToFileURL} from "node:url";
assert.equal(process.env.CI,"true");
const {chromium}=await import(pathToFileURL(join(process.env.RUNNER_TEMP,"schoolnet-visual-tools/node_modules/playwright/index.mjs")).href);
const origin="http://127.0.0.1:5181";
const server=spawn(process.execPath,["node_modules/vite/bin/vite.js","--config","tests/r25-final-audit/dependency-ui/vite.config.mjs"],{stdio:["ignore","pipe","pipe"]});
let browser,logs="";server.stdout.on("data",c=>logs+=c);server.stderr.on("data",c=>logs+=c);
try{
 for(let i=0;i<100;i++){
  if(server.exitCode!==null)throw Error("Vite exited");
  try{if((await fetch(origin)).ok)break;}catch{}
  if(i===99)throw Error("Vite unavailable");
  await new Promise(r=>setTimeout(r,250));
 }
 browser=await chromium.launch({executablePath:process.env.SCHOOLNET_CHROME_PATH,args:["--no-sandbox"]});
 const context=await browser.newContext({viewport:{width:1280,height:900},serviceWorkers:"block"});
 const external=[],errors=[];
 await context.route("**/*",route=>{const url=new URL(route.request().url());if(url.origin===origin||url.protocol==="data:")return route.continue();external.push(url.origin);return route.abort();});
 const page=await context.newPage();page.on("pageerror",e=>errors.push(e.message));
 await page.goto(origin);
 const editor=page.getByRole("region",{name:"Éditeur réel"}),content=editor.locator(".tiptap"),safe=page.getByRole("region",{name:"Aperçu sécurisé"}),untrusted=page.getByRole("region",{name:"Contenu non fiable"});
 const visible=loc=>loc.waitFor({state:"visible",timeout:15000});
 await visible(content);await visible(safe.getByText("Consigne fictive",{exact:true}));
 await content.fill("Calcul fictif");await visible(safe.getByText("Calcul fictif",{exact:true}));
 await content.press("Control+a");await editor.getByRole("button",{name:"B",exact:true}).click();await visible(safe.locator("strong").filter({hasText:"Calcul fictif"}));
 await editor.getByRole("button",{name:"Centre",exact:true}).click();
 await page.waitForFunction(()=>document.querySelector('[aria-label="Aperçu sécurisé"] p')?.style.textAlign==="center");
 await content.press("End");await editor.getByRole("button",{name:"∑ Symboles",exact:true}).click();await editor.getByRole("button",{name:"π",exact:true}).click();await visible(safe.getByText(/π/).first());
 await page.getByRole("button",{name:"Verrouiller",exact:true}).click();await page.waitForFunction(()=>document.querySelector(".tiptap")?.getAttribute("contenteditable")==="false");assert.ok(await editor.getByRole("button",{name:"B",exact:true}).isDisabled());
 await page.getByRole("button",{name:"Recharger une consigne",exact:true}).click();await visible(safe.locator("strong").filter({hasText:"Texte rechargé"}));await visible(content.getByText("Texte rechargé",{exact:true}));
 await page.getByRole("button",{name:"Déverrouiller",exact:true}).click();await page.waitForFunction(()=>document.querySelector(".tiptap")?.getAttribute("contenteditable")==="true");
 await visible(untrusted.getByText(/Texte conservé/));assert.equal(await untrusted.locator("a,script,img,[onclick]").count(),0);assert.doesNotMatch(await untrusted.innerText(),/contenu supprimé/);
 await page.getByRole("link",{name:"Formule",exact:true}).click();
 const formula=page.getByRole("region",{name:"Formule KaTeX"});
 await visible(formula.locator(".katex"));assert.equal(await formula.locator(".katex-error").count(),0);
 await page.getByRole("button",{name:"Retour",exact:true}).click();await visible(safe.locator("strong").filter({hasText:"Texte rechargé"}));
 await page.setViewportSize({width:390,height:844});assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+1));
 assert.deepEqual(await page.evaluate(()=>[localStorage.length,sessionStorage.length]),[0,0]);
 assert.deepEqual(external,[]);assert.deepEqual(errors,[]);
 console.log("PASS F3-F dependency browser: actual RichTextEditor and SafeRichText, formatting, symbols, external value, read-only, KaTeX runtime and React Router navigation");
}finally{if(browser)await browser.close();server.kill();if(/error/i.test(logs))console.log(logs.slice(-5000));}
