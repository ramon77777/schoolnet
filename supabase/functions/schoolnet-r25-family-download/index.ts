// CANDIDATE ONLY: kept outside supabase/functions. Not deployable by
// the existing production package. Requires a separate reviewed release.
import {createFamilyDownloadHandler} from "./familyDownload.mjs";
import {createFamilyIO} from "./familyIO.mjs";
Deno.serve(createFamilyDownloadHandler(createFamilyIO({
 url:Deno.env.get("SUPABASE_URL"),
 anon:Deno.env.get("SUPABASE_ANON_KEY"),
 service:Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
 enabled:Deno.env.get("SCHOOLNET_R25_FAMILY_ENABLED")
})));
