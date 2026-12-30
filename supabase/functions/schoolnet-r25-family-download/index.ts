// CANDIDATE ONLY: kept outside supabase/functions. Not deployable by
// the existing production package. Requires a separate reviewed release.
import {createFamilyDownloadHandler} from "./familyDownload.mjs";
import {createFamilyIO} from "./familyIO.mjs";
const legacy=createFamilyDownloadHandler(createFamilyIO({
 url:Deno.env.get("SUPABASE_URL"),
 anon:Deno.env.get("SUPABASE_ANON_KEY"),
 service:Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),
 enabled:Deno.env.get("SCHOOLNET_R25_FAMILY_ENABLED")
}));
import {createOperationalReleaseHandler,createOperationalReleaseIO} from "../_shared/r25OperationalRelease.mjs";
const operational=createOperationalReleaseHandler("family",createOperationalReleaseIO({
 url:Deno.env.get("SUPABASE_URL"),anon:Deno.env.get("SUPABASE_ANON_KEY"),service:Deno.env.get("SUPABASE_SERVICE_ROLE_KEY"),enabled:Deno.env.get("SCHOOLNET_R25_OPERATIONAL_FAMILY_ENABLED")
}));
Deno.serve(req=>new URL(req.url).pathname.endsWith("/schoolnet-r25-family-download/operational")?operational(req):legacy(req));
