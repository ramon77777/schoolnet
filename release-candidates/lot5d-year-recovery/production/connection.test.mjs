import test from "node:test";
import assert from "node:assert/strict";
import {connectionConfig} from "./connection.mjs";
import entry from "./vercel.mjs";
const role="lot5d_recovery_gateway",project="anttmbhaphkhmkoqsofd";
const base={LOT5D_RECOVERY_DATABASE_URL:`postgresql://${role}:fixture@db.${project}.supabase.co:5432/postgres`,LOT5D_RECOVERY_DB_CA_PEM:"fixture—not a real CA",LOT5D_RECOVERY_ANON_KEY:"fixture"};
test("direct TLS pin: exact account, host, certificate validation",()=>{
 const o=connectionConfig(base);assert.equal(o.ssl.rejectUnauthorized,true);assert.equal(o.ssl.servername,o.host);assert.equal(o.user,role);assert.equal(o.max,2);
});
test("session pooler: host explicit and project-specific role",()=>{
 // Fixture host only; not a claim about actual cluster assigned by Supabase.
 const host="aws-9-eu-west-1.pooler.supabase.com";
 const e={...base,LOT5D_RECOVERY_DB_MODE:"session",LOT5D_RECOVERY_POOLER_HOST:host,LOT5D_RECOVERY_DATABASE_URL:`postgresql://${role}.${project}:fixture@${host}:5432/postgres`};
 assert.equal(connectionConfig(e).ssl.rejectUnauthorized,true);
 for(const bad of [{...e,LOT5D_RECOVERY_POOLER_HOST:"aws-8-eu-west-1.pooler.supabase.com"},{...e,LOT5D_RECOVERY_DATABASE_URL:e.LOT5D_RECOVERY_DATABASE_URL.replace(project,"otherproject")},{...e,LOT5D_RECOVERY_DATABASE_URL:e.LOT5D_RECOVERY_DATABASE_URL.replace(":5432",":6543")}])assert.throws(()=>connectionConfig(bad));
});
test("rejects wrong endpoint, postgres, override options, missing CA",()=>{
 for(const bad of [{...base,LOT5D_RECOVERY_DATABASE_URL:base.LOT5D_RECOVERY_DATABASE_URL.replace(role,"postgres")},{...base,LOT5D_RECOVERY_DATABASE_URL:base.LOT5D_RECOVERY_DATABASE_URL+"?sslmode=disable"},{...base,LOT5D_RECOVERY_DATABASE_URL:base.LOT5D_RECOVERY_DATABASE_URL.replace("supabase.co","example.com")},{...base,LOT5D_RECOVERY_DB_CA_PEM:""}])assert.throws(()=>connectionConfig(bad));
});
test("Vercel entry remains disabled in previews or without flag even with invalid DB credentials",async()=>{
 const request=new Request("https://schoolnet-snowy.vercel.app/api/lot5d/recovery",{method:"POST"});
 process.env.VERCEL_ENV="preview";process.env.LOT5D_RECOVERY_ENABLED="true";
 assert.equal((await entry.fetch(request)).status,404);
 process.env.VERCEL_ENV="production";delete process.env.LOT5D_RECOVERY_ENABLED;
 assert.equal((await entry.fetch(request)).status,404);
 process.env.LOT5D_RECOVERY_ENABLED="true";delete process.env.LOT5D_RECOVERY_DATABASE_URL;
 assert.equal((await entry.fetch(request)).status,503);
});
