// Candidate for api/lot5d/recovery.mjs, not installed there.
// PG dependency and CA must be installed after a separately authorized release.
import {createHandler} from "./handler.mjs";
import pg from "pg";
import {connectionConfig} from "./connection.mjs";
const project="anttmbhaphkhmkoqsofd";
const origin="https://schoolnet-snowy.vercel.app";
let handler;
export default {async fetch(request){
 if(process.env.VERCEL_ENV!=="production"||process.env.LOT5D_RECOVERY_ENABLED!=="true")
  return new Response(null,{status:404,headers:{"cache-control":"no-store"}});
 try{
  if(!handler){
   const env=process.env;
   const pool=new pg.Pool(connectionConfig(env));
   pool.on("error",()=>{}); // Do not log DSN, tokens or pupil data.
   handler=createHandler({enabled:true,origin,authUrl:"https://"+project+".supabase.co/auth/v1/user",anonKey:env.LOT5D_RECOVERY_ANON_KEY,pool});
  }
  return await handler(request);
 }catch{return new Response(JSON.stringify({error:"unavailable"}),{status:503,headers:{"content-type":"application/json","cache-control":"no-store"}});}
}};
