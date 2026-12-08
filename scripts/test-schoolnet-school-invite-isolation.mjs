import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {buildSchoolInviteLink} from "../supabase/functions/schoolnet-admin-invitation/schoolInviteLink.ts";
import {isSchoolInviteLocation,parseSchoolInvite,passwordChangeMessage} from "../src/features/auth/lib/schoolInviteModel.ts";
import {createSchoolInviteFlow} from "../src/features/auth/lib/schoolInviteFlow.ts";
const A="00000000-0000-4000-8000-000000000001",B="00000000-0000-4000-8000-000000000002",HASH="a".repeat(56),URL0="https://schoolnet-snowy.vercel.app/auth/reset-password?mode=school-invite";
const url=new URL(buildSchoolInviteLink(new URL(URL0),"invite",A,HASH));
const invitation=parseSchoolInvite(url.search,url.hash);
assert.deepEqual(invitation,{token:HASH,kind:"invite",target:A});
test("only exact expected link format; obsolete and duplicate links fail closed",()=>{
 for(const [search,hash] of [["?mode=school-invite","#access_token=old&type=invite"],["",url.hash],["?mode=school-invite&mode=school-invite",url.hash],[url.search,url.hash+"&sn_invite_target="+B],[url.search,url.hash+"&access_token=bad"]]){
  assert.equal(isSchoolInviteLocation(search,hash),true);
  assert.equal(parseSchoolInvite(search,hash),null);
 }
 assert.equal(isSchoolInviteLocation("?mode=student-invite","#access_token=old"),false);
 assert.equal(isSchoolInviteLocation("?mode=family-invite",""),false);
 assert.throws(()=>buildSchoolInviteLink(new URL("https://evil.example/auth/reset-password?mode=school-invite"),"invite",A,HASH));
 assert.throws(()=>buildSchoolInviteLink(new URL(URL0),"invite",A,"bad"));
 assert.throws(()=>buildSchoolInviteLink(new URL(URL0),"invite",A,"a".repeat(64)));
 assert.equal(url.search,"?mode=school-invite");
 assert.ok(!url.search.includes(HASH)&&!url.hash.includes("access_token"));
});
function fixture({otpUser=A,role="school_admin",otpError=null,updateError=null}={}){
 let session=null,remote=A,updates=0,signOuts=0,verifies=0,checked=0;
 const user=id=>({id,email:"qa@example.test"});
 const client={auth:{
  verifyOtp:async()=>{verifies++;if(otpError)return{error:otpError,data:{}};session={user:user(otpUser),access_token:"proof",expires_at:Math.floor(Date.now()/1000)+120};return{data:{session,user:session.user},error:null};},
  getSession:async()=>({data:{session},error:null}),
  getUser:async()=>{checked++;return{data:{user:user(remote)},error:null};},
  updateUser:async()=>{updates++;return updateError?{error:updateError,data:{}}:{data:{user:session.user},error:null};},
  signOut:async(o)=>{assert.deepEqual(o,{scope:"local"});signOuts++;session=null;return{error:null};}
 },from:()=>({select:()=>({eq:()=>({maybeSingle:async()=>({data:{id:session.user.id,role},error:null})})})})};
 return{controller:createSchoolInviteFlow(client,invitation),stats:()=>({updates,signOuts,verifies,checked}),swap:()=>{session={...session,user:user(B),access_token:"other"};remote=B},remote:()=>{remote=B}};
}
test("before OTP no password mutation; exact invited identity and role only",async()=>{
 const f=fixture();await assert.rejects(f.controller.changePassword("long-password-123"));assert.equal(f.stats().updates,0);
 assert.deepEqual(await f.controller.verify(),{email:"qa@example.test"});
 await f.controller.changePassword("long-password-123");assert.equal(f.stats().updates,1);assert.equal(f.stats().signOuts,1);assert.ok(f.stats().checked>=2);
 await assert.rejects(f.controller.changePassword("other-password-123"));assert.equal(f.stats().updates,1);
});
for(const [name,opts] of [["OTP for another administrator",{otpUser:B}],["student role",{role:"student"}],["expired link",{otpError:{code:"otp_expired"}}]]){
 test(name+" rejected, no mutation or retry",async()=>{const f=fixture(opts);await assert.rejects(f.controller.verify());await assert.rejects(f.controller.changePassword("long-password-123"));await assert.rejects(f.controller.verify());assert.equal(f.stats().updates,0);assert.equal(f.stats().verifies,1);});
}
test("identity or token switch between verification and submit denied",async()=>{
 for(const swap of ["swap","remote"]){const f=fixture();await f.controller.verify();f[swap]();await assert.rejects(f.controller.changePassword("long-password-123"));assert.equal(f.stats().updates,0);}
});
test("same_password is precise and does not report success; no ambiguous write retry",async()=>{
 const f=fixture({updateError:{code:"same_password"}});await f.controller.verify();await assert.rejects(f.controller.changePassword("long-password-123"));assert.equal(f.stats().updates,1);assert.equal(f.stats().signOuts,0);assert.match(passwordChangeMessage({code:"same_password"}),/déjà utilisé/);
 const g=fixture({updateError:new Error("network")});await g.controller.verify();await assert.rejects(g.controller.changePassword("long-password-123"));await assert.rejects(g.controller.changePassword("long-password-123"));assert.equal(g.stats().updates,1);
});
test("production integration selects independent school page and blocks SDK URL detection",()=>{
 const client=readFileSync("src/lib/supabaseClient.ts","utf8"),page=readFileSync("src/features/auth/pages/ResetPasswordPage.tsx","utf8"),isolated=readFileSync("src/features/auth/pages/SchoolInvitePasswordPage.tsx","utf8");
 assert.match(client,/detectSessionInUrl: typeof window === "undefined" \|\| !isSchoolInviteLocation/);
 assert.match(client,/persistSession:false,autoRefreshToken:false,detectSessionInUrl:false,storageKey:/);
 assert.match(page,/schoolInviteMode \? <SchoolInvitePasswordPage \/> : <ExistingResetPasswordPage/);
 assert.match(isolated,/createSchoolInviteFlow\(createSchoolInviteClient\(\),invite\)/);
 assert.doesNotMatch(isolated,/localStorage|sessionStorage|console\.|supabase\.auth/);
});
