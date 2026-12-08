// Isolated visual harness only: never imported by the app or Vercel.
import {defineConfig} from "vite";
import react from "@vitejs/plugin-react";
import {fileURLToPath} from "node:url";
import {resolve} from "node:path";
const root=fileURLToPath(new URL(".",import.meta.url));
const repo=resolve(root,"../..");
export default defineConfig(({command})=>{
 if(command!=="serve")throw Error("VISUAL_LAB_DEV_ONLY");
 return {
  root,envDir:false,envPrefix:"SCHOOLNET_VISUAL_",publicDir:false,
  plugins:[{name:"deny-real-auth-and-api",enforce:"pre",load(id){
   if(/\/src\/(?:lib\/supabaseClient|lib\/auth\/AuthProvider|features\/official-documents\/lib\/hostedPublicationApi)\.[tj]sx?(?:\?|$)/.test(id.replaceAll("\\","/")))throw Error("REAL_TRANSPORT_FORBIDDEN_IN_VISUAL_LAB");
  }},react()],
  resolve:{alias:[
   {find:"@/lib/auth/AuthProvider",replacement:resolve(root,"fixtureAuth.jsx")},
   {find:/^\.\.\/lib\/hostedPublicationApi$/,replacement:resolve(root,"fixtureApi.js")},
   {find:"@",replacement:resolve(repo,"src")}
  ]},
  css:{postcss:repo},
  server:{host:"127.0.0.1",port:5176,strictPort:true,hmr:false,fs:{allow:[repo]},
   headers:{"Content-Security-Policy":"default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'","Cache-Control":"no-store"}}
 };
});
