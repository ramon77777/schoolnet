import { createGateway } from './gateway.ts';
// Proposed production gateway; NOT deployed.
Deno.serve(createGateway({
  origin:Deno.env.get('SUPABASE_URL')??'', expectedOrigin:'https://anttmbhaphkhmkoqsofd.supabase.co',
  publicKey:Deno.env.get('SUPABASE_ANON_KEY')??'', serverKey:Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')??'',
  rpc:'schoolnet_s4f_gateway_authorize', buckets:['homework-submissions','assessment-instructions','course-resources'],
  webOrigins:['https://schoolnet-snowy.vercel.app'],
}));
