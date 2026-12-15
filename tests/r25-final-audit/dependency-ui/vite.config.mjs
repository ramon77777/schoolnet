import {defineConfig} from "vite";
import react from "@vitejs/plugin-react";
import {fileURLToPath} from "node:url";
import {resolve} from "node:path";
const root=fileURLToPath(new URL(".",import.meta.url)),repo=resolve(root,"../../..");
export default defineConfig(({command})=>{
 if(command!=="serve")throw Error("DEPENDENCY_SMOKE_DEV_ONLY");
 return {root,envDir:false,envPrefix:"SCHOOLNET_VISUAL_",publicDir:false,
  plugins:[{name:"deny-hosted-transport",enforce:"pre",load(id){
   if(/\/src\/(?:lib\/supabaseClient|lib\/auth\/AuthProvider|features\/official-documents\/lib\/r25PublicationUiApi)\.[tj]sx?(?:\?|$)/.test(id.replaceAll("\\","/")))throw Error("REAL_TRANSPORT_FORBIDDEN");
  }},react()],
  resolve:{alias:{"@":resolve(repo,"src")}},css:{postcss:repo},
  server:{host:"127.0.0.1",port:5181,strictPort:true,hmr:false,fs:{allow:[repo]},headers:{"Content-Security-Policy":"default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; font-src 'self' data:; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'","Cache-Control":"no-store"}}
 };
});
