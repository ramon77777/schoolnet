// Render pure production view components using the same Vite/React compiler.
// No browser account, network, or candidate activation needed.
import assert from "node:assert/strict";
import {createServer} from "vite";
import {createElement} from "react";
import {renderToStaticMarkup} from "react-dom/server";
const server=await createServer({server:{middlewareMode:true,hmr:false},appType:"custom"});
try{
 const {R25ModeCards,R25History,R25FamilyList}=await server.ssrLoadModule("/src/features/official-documents/components/R25PublicationViews.tsx");
 const id=n=>"a1000000-0000-4000-8000-"+String(n).padStart(12,"0"),date="2026-12-09T12:00:00+00:00";
 const initial={schoolId:id(1),configured:false,configurationId:null,version:0,mode:null,configuredAt:null,canConfigure:true};
 const current={...initial,configured:true,configurationId:id(2),version:1,mode:"simplified",configuredAt:date};
 const card=(config,editable,selected)=>renderToStaticMarkup(createElement(R25ModeCards,{config,editable,selected,disabled:false,onSelect:()=>{}}));
 const unconfigured=card(initial,true,null);assert.match(unconfigured,/Aucun mode n’a été configuré/);assert.match(unconfigured,/Mode simplifié/);assert.match(unconfigured,/Mode avancé/);assert.equal((unconfigured.match(/type="radio"/g)??[]).length,2);
 const readonly=card({...current,canConfigure:false},false,"simplified");assert.match(readonly,/Consultation uniquement/);assert.doesNotMatch(readonly,/type="radio"/);
 const history=renderToStaticMarkup(createElement(R25History,{rows:[{configurationId:id(2),version:1,mode:"simplified",actorId:id(3),reason:"QA décision",createdAt:date}],version:1}));assert.match(history,/Version 1/);assert.match(history,/QA décision/);
 const doc={caseId:id(4),publicationId:id(5),revision:1,bytes:1000,schoolName:"École fictive",schoolYearName:"2026-2027",className:"6e A",periodName:"Premier trimestre",studentName:"Élève fictif",publishedAt:date,specimenOnly:true};
 const family=renderToStaticMarkup(createElement(R25FamilyList,{rows:[doc],busy:false,activeId:null,onDownload:()=>{}}));assert.match(family,/Élève fictif/);assert.match(family,/Télécharger le bulletin/);assert.doesNotMatch(family,/https?:\/\//);
 console.log("PASS React SSR: unconfigured mode, two choices, read-only mode, version history and family document card");
}finally{await server.close();}
