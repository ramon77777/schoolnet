// CANDIDATE ONLY: not in supabase/functions or any hosted release package.
import {createPublicationHandler} from "./publication.mjs";
import {createPublicationIO} from "./publicationIO.mjs";
const legacy=createPublicationHandler(createPublicationIO({
 url:Deno.env.get("SUPABASE_URL"),
 anon:Deno.env.get("SUPABASE_ANON_KEY"),
 service:Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
 enabled:Deno.env.get("SCHOOLNET_R25_PUBLICATION_ENABLED")
}));
import {createOperationalReleaseHandler,createOperationalReleaseIO} from "../_shared/r25OperationalRelease.mjs";
import {renderR25OperationalBulletin} from "../schoolnet-r25-pdf-preparation/schoolnetR25OperationalPdf.mjs";
const operational=createOperationalReleaseHandler("publication",createOperationalReleaseIO({
 url:Deno.env.get("SUPABASE_URL"),anon:Deno.env.get("SUPABASE_ANON_KEY"),service:Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),enabled:Deno.env.get("SCHOOLNET_R25_OPERATIONAL_PUBLICATION_ENABLED")
}),renderR25OperationalBulletin);
Deno.serve(req=>new URL(req.url).pathname.endsWith("/schoolnet-r25-publication/operational")?operational(req):legacy(req));
