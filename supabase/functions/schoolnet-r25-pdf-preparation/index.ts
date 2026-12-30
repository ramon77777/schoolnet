// CANDIDATE ONLY. Package with exact publication.mjs and professional renderer.
// No file inside supabase/functions; no hosted grants or deployment.
import {createPdfPreparationHandler} from "./pdfPreparation.mjs";
import {createPdfPreparationIO} from "./pdfPreparationIO.mjs";
import {renderR25ProfessionalBulletin} from "./schoolnetR25ProfessionalPdf.mjs";
const legacy=createPdfPreparationHandler(createPdfPreparationIO({
 url:Deno.env.get("SUPABASE_URL"),
 anon:Deno.env.get("SUPABASE_ANON_KEY"),
 service:Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
 enabled:Deno.env.get("SCHOOLNET_R25_PDF_PREPARATION_ENABLED")
}),renderR25ProfessionalBulletin);

// Candidate: add route only; preserve the original handler and flags.
import {createOperationalPreviewHandler,createOperationalPreviewIO,isOperationalPreviewPath} from "./operationalPreview.mjs";
import {renderR25OperationalBulletin} from "./schoolnetR25OperationalPdf.mjs";
const operational=createOperationalPreviewHandler(createOperationalPreviewIO({
 url:Deno.env.get("SUPABASE_URL"),
 anon:Deno.env.get("SUPABASE_ANON_KEY"),
 enabled:Deno.env.get("SCHOOLNET_R25_OPERATIONAL_PDF_ENABLED")
}),renderR25OperationalBulletin);
Deno.serve(req=>isOperationalPreviewPath(req.url)?operational(req):legacy(req));
