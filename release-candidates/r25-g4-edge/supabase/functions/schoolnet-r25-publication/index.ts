// CANDIDATE ONLY: not in supabase/functions or any hosted release package.
import {createPublicationHandler} from "./publication.mjs";
import {createPublicationIO} from "./publicationIO.mjs";
Deno.serve(createPublicationHandler(createPublicationIO({
 url:Deno.env.get("SUPABASE_URL"),
 anon:Deno.env.get("SUPABASE_ANON_KEY"),
 service:Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
 enabled:Deno.env.get("SCHOOLNET_R25_PUBLICATION_ENABLED")
})));
