import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readdirSync, readFileSync, writeFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { build } from "esbuild";
const dir=mkdtempSync(join(tmpdir(),"s4f-"));
try {
  const fixture=resolve("tests/s4f-administration/browser.fixture.mjs");
  await build({alias:{"@/lib/supabaseClient":fixture,"@/lib/auth/AuthProvider":fixture,"@":resolve("src")},
    bundle:true,platform:"browser",jsx:"automatic",outfile:join(dir,"ui.js"),
    define:{"process.env.NODE_ENV":'"production"'},
    stdin:{resolveDir:process.cwd(),loader:"jsx",contents:`
      import {createRoot} from "react-dom/client";
      import {MemoryRouter} from "react-router-dom";
      import Dashboard from "@/features/schools/pages/LocalSchoolDashboard";
      import { localAuditCsv } from "@/features/schools/lib/localSchoolAdministrationApi";
      const csv=localAuditCsv([{action:"=cmd",created_at:"2026-12-28T09:00:00Z"}]);
      document.body.dataset.csvSafe=String(csv.includes("Autre opération administrative")&&!csv.includes("=cmd"));
      createRoot(document.getElementById("app")).render(<MemoryRouter><Dashboard/></MemoryRouter>);
      setTimeout(()=>{document.body.dataset.noOverflow=String(document.documentElement.scrollWidth<=window.innerWidth+1);},1800);
    `}
  });
  const css=readdirSync("dist/assets").filter(name=>name.endsWith(".css")).map(name=>readFileSync(join("dist/assets",name),"utf8")).join("\n");
  assert.ok(css.length>100,"compiled app CSS missing");
  writeFileSync(join(dir,"app.css"),css);
  const html=join(dir,"index.html");
  writeFileSync(html,'<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src \'none\'; script-src \'self\'; style-src \'self\' \'unsafe-inline\'"><link rel="stylesheet" href="app.css"><body><main id="app"></main><script src="ui.js"></script>');
  function run(mode,width) {
    const dom=execFileSync("google-chrome",["--headless","--no-sandbox","--disable-gpu","--disable-background-networking","--no-first-run","--user-data-dir="+join(dir,mode+width),"--window-size="+width+",900","--virtual-time-budget=4000","--dump-dom",pathToFileURL(html).href+"#"+mode],{encoding:"utf8",timeout:30000,stdio:["ignore","pipe","pipe"]});
    assert.ok(dom.includes('data-csv-safe="true"'),"export sanitization");
    assert.ok(!dom.includes("École B INTERDITE")&&!dom.includes("forbidden@example.invalid")&&!dom.includes("=FOREIGN"),"foreign school leaked");
    return dom;
  }
  for(const width of [1280,390]){
    const dom=run("authorized",width);
    for(const text of ["École A","Administration locale","E-mail non renseigné","2026-2027","Journal administratif","Établissement créé","Exporter le journal","Fil de classe"]) assert.ok(dom.includes(text),text);
    assert.ok(dom.includes('data-no-overflow="true"'),"horizontal overflow "+width);
    console.log("S4F_PASS browser authorized "+width);
  }
  for(const mode of ["denied","wrong","audit-error"]){
    const dom=run(mode,1280);
    assert.ok(dom.includes("Accès non confirmé")&&!dom.includes("Établissement créé"),mode+" not fail closed");
    console.log("S4F_PASS browser "+mode);
  }
  for(const mode of ["empty","demo"]){
    const dom=run(mode,1280);
    assert.ok(dom.includes("Aucun établissement actif")&&!dom.includes("Journal administratif"),mode);
    if(mode==="demo")assert.ok(!dom.includes("data-calls="),"demo made network queries");
    console.log("S4F_PASS browser "+mode);
  }
} finally {rmSync(dir,{recursive:true,force:true});}
