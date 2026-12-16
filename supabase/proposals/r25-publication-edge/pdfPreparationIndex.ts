// CANDIDATE ONLY. Package with exact publication.mjs and professional renderer.
// No file inside supabase/functions; no hosted grants or deployment.
import {createPdfPreparationHandler} from "./pdfPreparation.mjs";
import {createPdfPreparationIO} from "./pdfPreparationIO.mjs";
import {renderR25ProfessionalBulletin} from "../r25-professional-pdf/schoolnetR25ProfessionalPdf.mjs";
Deno.serve(createPdfPreparationHandler(createPdfPreparationIO({
 url:Deno.env.get("SUPABASE_URL"),
 anon:Deno.env.get("SUPABASE_ANON_KEY"),
 service:Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
 enabled:Deno.env.get("SCHOOLNET_R25_PDF_PREPARATION_ENABLED")
}),renderR25ProfessionalBulletin));
