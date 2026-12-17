// Candidate for api/lot5d/recovery.mjs, not installed there.
// PG dependency and CA must be installed after a separately authorized release.
import {createHandler} from "./handler.mjs";
import pg from "pg";
const project="anttmbhaphkhmkoqsofd";
const origin="https://schoolnet-snowy.vercel.app";
let handler;
export default {async fetch(request){
 if(process.env.VERCEL_ENV!=="production"||process.env.LOT5D_RECOVERY_ENABLED!=="true")
  return new Response(null,{status:404,headers:{"cache-control":"no-store"}});
 try{
  if(!handler){
   const env=process.env;
   const url=new URL(env.LOT5D_RECOVERY_DATABASE_URL);
   // Direct TLS to the exact project, no DSN overrides of driver security.
   if(url.protocol!=="postgresql:"||url.hostname!=="db."+project+".supabase.co"||url.port!=="5432"||url.pathname!=="/postgres"||url.username!=="lot5d_recovery_gateway"||!url.password||url.search||url.hash||!env.LOT5D_RECOVERY_DB_CA_PEM||!env.LOT5D_RECOVERY_ANON_KEY)throw Error();
   const pool=new pg.Pool({host:url.hostname,port:5432,database:"postgres",user:url.username,password:decodeURIComponent(url.password),ssl:{ca:env.LOT5D_RECOVERY_DB_CA_PEM,rejectUnauthorized:true},max:2,connectionTimeoutMillis:3000,idleTimeoutMillis:10000,statement_timeout:8000,query_timeout:10000,application_name:"schoolnet-lot5d-recovery"});
   pool.on("error",()=>{}); // Do not log DSN, tokens or pupil data.
   handler=createHandler({enabled:true,origin,authUrl:"https://"+project+".supabase.co/auth/v1/user",anonKey:env.LOT5D_RECOVERY_ANON_KEY,pool});
  }
  return await handler(request);
 }catch{return new Response(JSON.stringify({error:"unavailable"}),{status:503,headers:{"content-type":"application/json","cache-control":"no-store"}});}
}};
