import {defineConfig} from "vite";
import react from "@vitejs/plugin-react";
import {fileURLToPath} from "node:url";
import {resolve} from "node:path";
const root=fileURLToPath(new URL(".",import.meta.url)),repo=resolve(root,"../..");
export default defineConfig(({command})=>{
 if(command!=="serve")throw Error("VISUAL_LAB_DEV_ONLY");
 return {root,envDir:false,envPrefix:"SCHOOLNET_VISUAL_",publicDir:false,
 plugins:[{name:"forbid-real-backend",enforce:"pre",load(id){if(/\/src\/(?:lib\/supabaseClient|lib\/auth\/AuthProvider|features\/timetable\/lib\/schoolTimetable(?:Reader)?Api)\.[tj]sx?(?:\?|$)/.test(id.replaceAll("\\","/")))throw Error("REAL_TRANSPORT_FORBIDDEN")}},react()],
 resolve:{alias:{"@":resolve(repo,"src")}},css:{postcss:repo},
 server:{host:"127.0.0.1",port:5177,strictPort:true,hmr:false,fs:{allow:[repo]},headers:{"Content-Security-Policy":"default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'","Cache-Control":"no-store"}}};
});
