// CI-only. No hosted connections or production users. CLI outputs are never logged.
import assert from "node:assert/strict";
import {execFileSync} from "node:child_process";
import {createClient} from "@supabase/supabase-js";
import {randomUUID} from "node:crypto";
import {buildSchoolInviteLink} from "../supabase/functions/schoolnet-admin-invitation/schoolInviteLink.ts";
import {parseSchoolInvite} from "../src/features/auth/lib/schoolInviteModel.ts";
import {createSchoolInviteFlow} from "../src/features/auth/lib/schoolInviteFlow.ts";
assert.equal(process.env.CI,"true");
const cfg=JSON.parse(execFileSync("supabase",["status","-o","json"],{cwd:"tests/s4c3c35-supabase-ci",encoding:"utf8",stdio:["ignore","pipe","pipe"]}));
assert.match(cfg.API_URL,/^http:\/\/(?:127\.0\.0\.1|localhost):56821$/);
const api=cfg.API_URL,anon=cfg.ANON_KEY,service=cfg.SERVICE_ROLE_KEY;
assert.ok(anon&&service);
const opts=()=>({auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false,storageKey:randomUUID()}});
const owner=createClient(api,service,opts());
const psql=sql=>execFileSync("docker",["exec","-i","supabase_db_schoolnet_s4c3c35_full_auth_http_ci","psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1"],{input:sql,encoding:"utf8",stdio:["pipe","pipe","pipe"]});
psql("CREATE TABLE IF NOT EXISTS public.profiles(id uuid PRIMARY KEY,role text NOT NULL); ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY; CREATE POLICY qa_school_invite_self ON public.profiles FOR SELECT TO authenticated USING (id=auth.uid()); GRANT SELECT ON public.profiles TO authenticated;");
const email=()=>randomUUID()+"@example.test";
const password=()=>randomUUID()+"!Aa9";
const studentMail=email(),studentPassword=password();
const old=await owner.auth.admin.createUser({email:studentMail,password:studentPassword,email_confirm:true});assert.equal(old.error,null);
const shared=createClient(api,anon,opts());assert.equal((await shared.auth.signInWithPassword({email:studentMail,password:studentPassword})).error,null);
const oldSession=(await shared.auth.getSession()).data.session;
const redirect=new URL("https://schoolnet-snowy.vercel.app/auth/reset-password?mode=school-invite");
async function createInvite(){
 const targetEmail=email();const r=await owner.auth.admin.generateLink({type:"invite",email:targetEmail});assert.equal(r.error,null);assert.equal(r.data.properties.verification_type,"invite");
 const id=r.data.user.id;assert.match(id,/^[0-9a-f-]{36}$/);
 psql("INSERT INTO public.profiles(id,role) VALUES('"+id+"','school_admin');");
 assert.ok(/^[0-9a-f]{56}$/i.test(r.data.properties.hashed_token),"Expected GoTrue token hash format (do not print token)");
 return {targetEmail,id,token:r.data.properties.hashed_token};
}
const asInvite=(id,kind,hash)=>{const link=new URL(buildSchoolInviteLink(redirect,kind,id,hash));const parsed=parseSchoolInvite(link.search,link.hash);assert.ok(parsed);return parsed;};
const first=await createInvite(),newPassword=password();
const isolated=createClient(api,anon,opts()),flow=createSchoolInviteFlow(isolated,asInvite(first.id,"invite",first.token));
assert.equal((await flow.verify()).email,first.targetEmail);
await flow.changePassword(newPassword);
assert.equal((await isolated.auth.getSession()).data.session,null);
assert.equal((await shared.auth.getSession()).data.session.user.id,oldSession.user.id);
assert.equal((await shared.auth.getSession()).data.session.access_token,oldSession.access_token);
const login=createClient(api,anon,opts());assert.equal((await login.auth.signInWithPassword({email:first.targetEmail,password:newPassword})).error,null);
const replay=createSchoolInviteFlow(createClient(api,anon,opts()),asInvite(first.id,"invite",first.token));await assert.rejects(replay.verify());await assert.rejects(replay.changePassword(password()));
const next=await createInvite(),wrong=createSchoolInviteFlow(createClient(api,anon,opts()),asInvite(first.id,"invite",next.token));await assert.rejects(wrong.verify());await assert.rejects(wrong.changePassword(password()));
const recovery=await owner.auth.admin.generateLink({type:"recovery",email:first.targetEmail});assert.equal(recovery.error,null);assert.equal(recovery.data.properties.verification_type,"recovery");
const recovered=createSchoolInviteFlow(createClient(api,anon,opts()),asInvite(first.id,"recovery",recovery.data.properties.hashed_token));await recovered.verify();
await assert.rejects(recovered.changePassword(newPassword),e=>e.code==="same_password");
const newer=password();await recovered.changePassword(newer);
assert.equal((await login.auth.signInWithPassword({email:first.targetEmail,password:newer})).error,null);
// Renew the invitation for a still-unconfirmed account: actual GoTrue must
// accept the recovery token and allow password setup, not a mocked success.
const pending=await createInvite(),renew=await owner.auth.admin.generateLink({type:"recovery",email:pending.targetEmail});assert.equal(renew.error,null);
const pendingFlow=createSchoolInviteFlow(createClient(api,anon,opts()),asInvite(pending.id,"recovery",renew.data.properties.hashed_token));
await pendingFlow.verify();const pendingPassword=password();await pendingFlow.changePassword(pendingPassword);
assert.equal((await login.auth.signInWithPassword({email:pending.targetEmail,password:pendingPassword})).error,null);
assert.equal((await shared.auth.signInWithPassword({email:studentMail,password:studentPassword})).error,null);
console.log("PASS: SCHOOL_INVITE_REAL_AUTH invite, renew pending, recovery, replay, wrong target, same_password, student session unchanged");
