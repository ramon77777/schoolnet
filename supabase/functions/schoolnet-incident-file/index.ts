import { createGateway } from './gateway.ts';
import { BUCKET,createUploadGateway } from './upload.ts';
// 6.B.4 production only; JWT verification remains mandatory.
const config={
 origin:Deno.env.get('SUPABASE_URL')??'',expectedOrigin:'https://anttmbhaphkhmkoqsofd.supabase.co',
 publicKey:Deno.env.get('SUPABASE_ANON_KEY')??'',serverKey:Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')??'',
 rpc:'schoolnet_s6b_evidence_authorize',buckets:[BUCKET],
 webOrigins:['https://schoolnet-snowy.vercel.app'],
};
const download=createGateway(config),upload=createUploadGateway(config);
Deno.serve(req=>new URL(req.url).searchParams.get('op')==='upload'?upload(req):download(req));
