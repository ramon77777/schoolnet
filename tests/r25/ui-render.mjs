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
 const {R25OperatorControlView}=await server.ssrLoadModule("/src/features/official-documents/components/R25OperatorPanel.tsx");
 const caps=(...actions)=>Object.fromEntries(["publish","authorize","request","finalize","cancel","withdraw"].map(a=>[a,actions.includes(a)]));
 const entry={schoolId:id(1),caseId:id(4),bindingId:id(5),mode:"simplified",configurationVersion:1,caseVersion:3,revision:1,studentName:"Élève fictif",className:"6e A",schoolYearName:"2026-2027",periodName:"Premier trimestre",specimenOnly:true};
 const ctl={schoolId:entry.schoolId,caseId:entry.caseId,bindingId:entry.bindingId,configurationId:id(2),configurationVersion:1,caseVersion:3,revision:1,mode:"simplified",status:"ready",latestPendingId:null,publicationId:null,windowUntil:date,pendingUntil:null,sha256:"a".repeat(64),bytes:1000,specimenOnly:true,capabilities:caps("publish")};
 const operator=(row,controls,busy=false)=>renderToStaticMarkup(createElement(R25OperatorControlView,{entry:row,controls,busy,onAction:()=>{}}));
 const simple=operator(entry,ctl);assert.match(simple,/>Publier le bulletin<\/button>/);assert.doesNotMatch(simple,/>Autoriser la publication<\/button>/);
 const adv=operator({...entry,mode:"advanced"},{...ctl,mode:"advanced",capabilities:caps("authorize")});assert.match(adv,/>Autoriser la publication<\/button>/);assert.doesNotMatch(adv,/>Publier le bulletin<\/button>/);
 const pending=operator({...entry,mode:"advanced"},{...ctl,mode:"advanced",status:"requested",latestPendingId:id(7),pendingUntil:date,capabilities:caps("finalize")});assert.match(pending,/>Finaliser la publication<\/button>/);assert.doesNotMatch(pending,/>Demander la publication<\/button>/);
 const blocked=operator(entry,{...ctl,capabilities:caps()});assert.match(blocked,/Aucune action actuellement autorisée/);assert.doesNotMatch(blocked,/<button/);
 const retired=operator(entry,{...ctl,status:"withdrawn",latestPendingId:id(7),publicationId:id(8),sha256:null,bytes:null,capabilities:caps()});assert.match(retired,/Le spécimen a été retiré/);assert.doesNotMatch(retired,/<button/);
 assert.match(operator(entry,ctl,true),/<button[^>]*disabled/);
 const {R25PdfPreparationView}=await server.ssrLoadModule("/src/features/official-documents/components/R25PdfPreparationPanel.tsx");
 const empty={caseId:entry.caseId,caseVersion:3,artifactId:null,visaId:null,sha256:null,bytes:null,specimenOnly:true},prepared={...empty,artifactId:id(9),sha256:"a".repeat(64),bytes:8354};
 const prep=(status,preview=null,opened=false,reviewed=false,disabled=false)=>renderToStaticMarkup(createElement(R25PdfPreparationView,{entry,status,preview,opened,reviewed,disabled,pending:null,onStatus:()=>{},onPrepare:()=>{},onPreview:()=>{},onOpened:()=>{},onReviewed:()=>{},onVisa:()=>{}}));
 const closedPrep=prep(null);assert.match(closedPrep,/Vérifier l’accès à la préparation/);assert.doesNotMatch(closedPrep,/>Générer le bulletin PDF<\/button>/);
 assert.match(prep(empty),/>Générer le bulletin PDF<\/button>/);assert.doesNotMatch(prep(empty),/>Enregistrer le visa administratif<\/button>/);
 assert.match(prep({...empty,sha256:"a".repeat(64),bytes:8354}),/Reprendre la génération du PDF/);
 const awaiting=prep(prepared);assert.match(awaiting,/>Consulter le bulletin PDF<\/button>/);assert.match(awaiting,/<button[^>]*disabled[^>]*>Enregistrer le visa administratif<\/button>/);
 const reviewedPrep=prep(prepared,{url:"blob:fixture",status:prepared},true,true);assert.match(reviewedPrep,/Ouvrir le PDF dans un nouvel onglet/);assert.match(reviewedPrep,/<button[^>]*>Enregistrer le visa administratif<\/button>/);assert.doesNotMatch(reviewedPrep,/<button[^>]*disabled[^>]*>Enregistrer le visa administratif<\/button>/);
 assert.match(prep(prepared,{url:"blob:fixture",status:prepared},true,true,true),/<button[^>]*disabled[^>]*>Enregistrer le visa administratif<\/button>/);
 assert.doesNotMatch(prep({...prepared,visaId:id(10)}),/>Enregistrer le visa administratif<\/button>/);
 console.log("PASS React SSR: preparation denied by default, exact reserved/prepared/visa states and manual preview confirmation");
 const {R25AdminPick,R25AdminDecision}=await server.ssrLoadModule("/src/features/official-documents/components/R25AdminPublicationViews.tsx");
 const adminPicker=renderToStaticMarkup(createElement(R25AdminPick,{label:"Destinataire éligible",value:"",options:[{id:id(11),name:"Parent fictif"}],onChange:()=>{}}));assert.match(adminPicker,/Parent fictif/);assert.match(adminPicker,/Sélectionner/);
 const adminDecision=renderToStaticMarkup(createElement(R25AdminDecision,{title:"Retrait d’urgence",description:"Spécimen fictif",disabled:true,danger:true,onConfirm:()=>{}}));assert.match(adminDecision,/<button[^>]*disabled[^>]*>Retrait d’urgence<\/button>/);assert.doesNotMatch(adminDecision,/type="submit"/);
 console.log("PASS React SSR: administration explicit selection and disabled decision");
 console.log("PASS React SSR: operator single action, advanced separation, disabled and terminal states");
 console.log("PASS React SSR: unconfigured mode, two choices, read-only mode, version history and family document card");
}finally{await server.close();}
