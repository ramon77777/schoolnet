import {defineConfig} from "vite";
import react from "@vitejs/plugin-react";
import {fileURLToPath} from "node:url";
const root=fileURLToPath(new URL("./",import.meta.url));
const repo=fileURLToPath(new URL("../../",import.meta.url));
export default defineConfig(({command,mode})=>{
 if(command!=="serve"||mode!=="lot5d-annual-ci"||process.env.CI!=="true"||
    process.env.SCHOOLNET_ANNUAL_RECIPE!=="disposable-ci"||process.env.PGHOST!=="127.0.0.1"||
    process.env.PGDATABASE!=="schoolnet_lot5d_ci"||process.env.VITE_SUPABASE_URL)
   throw Error("Recette annuelle isolée uniquement.");
 return {root,plugins:[react()],envDir:root,server:{host:"127.0.0.1",port:5173,strictPort:true,fs:{allow:[repo]},
 proxy:{"/api/lot5d/annual":{target:"http://127.0.0.1:8787",changeOrigin:false},
 "/auth/v1":{target:"http://127.0.0.1:9999",changeOrigin:true,rewrite:path=>path.replace(/^\/auth\/v1/,"")}}}};
});
