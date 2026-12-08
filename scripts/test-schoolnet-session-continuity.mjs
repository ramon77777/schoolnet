import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {createSessionContinuity} from "../src/lib/auth/sessionContinuity.ts";
import {refreshCommittedRows} from "../src/features/official-documents/lib/refreshCommittedRows.ts";
const wait=()=>new Promise(resolve=>setTimeout(resolve,10));
const roleUser=(id="a",role="teacher")=>({id,role,email:id+"@example.test",fullName:id,isDemo:false});
const session=(id="a")=>({user:{id}});
function deferred(){let resolve,reject;const promise=new Promise((a,b)=>{resolve=a;reject=b;});return {promise,resolve,reject};}
function harness(){
 const states=[],requests=[];let demo=null;
 const c=createSessionContinuity({
  verify:s=>{const d=deferred();requests.push({s,...d});return d.promise;},
  publish:s=>states.push(s),readDemo:()=>demo,clearDemo:()=>{demo=null;},
 });
 return {c,states,requests,setDemo:d=>{demo=d;}};
}
test("focus SIGNED_IN and token refresh keep identical verified user and mounted route",async()=>{
 const h=harness();h.c.event("INITIAL_SESSION",session());assert.equal(h.requests.length,0,"auth callback must not start DB work");
 await wait();h.requests[0].resolve(roleUser());await wait();
 const original=h.states.at(-1);assert.equal(original.loading,false);
 for(const e of ["SIGNED_IN","TOKEN_REFRESHED","USER_UPDATED"]){
  h.c.event(e,session());assert.strictEqual(h.states.at(-1),original);
  await wait();h.requests.at(-1).resolve(roleUser());await wait();
  assert.strictEqual(h.states.at(-1),original);
 }
 assert.equal(h.states.length,1);h.c.dispose();
});
test("new account invalidates pending old reads; sign-out cannot resurrect a user",async()=>{
 const h=harness();h.c.event("INITIAL_SESSION",session());await wait();h.requests[0].resolve(roleUser());await wait();
 h.c.event("SIGNED_IN",session());await wait();const old=h.requests.at(-1);
 h.c.event("SIGNED_IN",session("b"));assert.deepEqual(h.states.at(-1),{user:null,loading:true});
 await wait();old.resolve(roleUser());await wait();assert.equal(h.states.at(-1).user,null);
 const next=h.requests.at(-1);h.c.event("SIGNED_OUT",null);assert.deepEqual(h.states.at(-1),{user:null,loading:false});
 next.resolve(roleUser("b","school_admin"));await wait();assert.equal(h.states.at(-1).user,null);
 h.c.initial(session("b"));await wait();assert.equal(h.states.at(-1).user,null);
 h.c.dispose();
});
test("same account role change is published, then a denial or network error fails closed",async()=>{
 const h=harness();h.c.event("INITIAL_SESSION",session());await wait();h.requests.at(-1).resolve(roleUser());await wait();
 h.c.event("TOKEN_REFRESHED",session());await wait();h.requests.at(-1).resolve(roleUser("a","parent"));await wait();
 assert.equal(h.states.at(-1).user.role,"parent");
 h.c.event("SIGNED_IN",session());await wait();h.requests.at(-1).reject(Error("SCHOOLNET_STUDENT_ACCOUNT_NOT_ENABLED"));await wait();
 assert.deepEqual(h.states.at(-1),{user:null,loading:false});h.c.dispose();
});
test("late initial read, duplicate events, demo and disposal cannot publish obsolete state",async()=>{
 const h=harness();h.c.event("INITIAL_SESSION",session());h.c.event("SIGNED_IN",session());h.c.initial(session("b"));
 await wait();assert.equal(h.requests.length,1);assert.equal(h.requests[0].s.user.id,"a");
 const d={id:"demo",role:"student",isDemo:true};h.setDemo(d);h.c.demo(d);h.requests[0].resolve(roleUser());await wait();
 assert.strictEqual(h.states.at(-1).user,d);
 h.c.event("SIGNED_IN",session());await wait();h.c.dispose();h.requests.at(-1).resolve(roleUser());await wait();
 assert.deepEqual(h.states.at(-1),{user:null,loading:true});
});
test("initial missing session can load explicit demo; explicit signout never falls back",()=>{
 const h=harness(),d={id:"demo",role:"teacher",isDemo:true};h.setDemo(d);h.c.initial(null);
 assert.strictEqual(h.states.at(-1).user,d);h.c.event("SIGNED_OUT",null);
 assert.deepEqual(h.states.at(-1),{user:null,loading:false});h.c.dispose();
});
test("newest failed verification beats older successful verification",async()=>{
 const h=harness();h.c.event("INITIAL_SESSION",session());await wait();const old=h.requests[0];
 h.c.event("TOKEN_REFRESHED",session());await wait();h.requests.at(-1).reject(Error("network"));await wait();
 old.resolve(roleUser());await wait();assert.deepEqual(h.states.at(-1),{user:null,loading:false});h.c.dispose();
});
test("post-commit refresh is read-only, updates only saved rows and preserves failure status",async()=>{
 const changes=[],seen=[];
 const n=await refreshCommittedRows([1,2,3],{stopped:()=>false,read:async id=>{seen.push(id);if(id===2)throw Error("read failed");return {revision:id+1};},update:(id,proof)=>changes.push([id,proof])});
 assert.deepEqual(seen,[1,2,3]);assert.deepEqual(changes,[[1,{revision:2}],[2,null],[3,{revision:4}]]);assert.equal(n,1);
 let stopped=false;
 assert.equal(await refreshCommittedRows([1,2],{stopped:()=>stopped,read:async()=>{stopped=true;return 1;},update:()=>assert.fail("stopped result must not publish")}),2);
});
test("provider and routes keep verification and intentional account/role reset wired",()=>{
 const provider=readFileSync("src/lib/auth/AuthProvider.tsx","utf8"),guards=readFileSync("src/routes/guards.tsx","utf8");
 assert.match(provider,/controller\.event\(event, session\)/);
 assert.match(provider,/schoolnet_no_email_my_session_enabled/);
 assert.match(provider,/fetchProfileSafe\(session\.user\.id\)/);
 assert.match(provider,/checkError \|\| enabled !== true/);
 assert.match(guards,/key=\{JSON\.stringify\(\[user\.id,user\.role,!!user\.isDemo\]\)\}/);
 assert.match(guards,/if \(loading\) return <FullPageLoader/);
 assert.match(guards,/if \(!allowed\.includes\(user\.role\)\)/);
 for(const name of ["HostedBatchReviewPanel","HostedBatchProductionPanel"]){
  const s=readFileSync("src/features/official-documents/components/"+name+".tsx","utf8");
  assert.match(s,/refreshCommittedRows\(savedRows/);
  assert.match(s,/outcome,selected:false,[^\n]*proof:null/);
 }
});

test("a failed real login cannot fall back to an earlier demo on a later null session",async()=>{
 const h=harness(),d={id:"demo",role:"teacher",isDemo:true};h.setDemo(d);h.c.initial(null);
 h.c.event("SIGNED_IN",session());await wait();h.requests.at(-1).reject(Error("profile denied"));await wait();
 h.c.event("SIGNED_IN",null);assert.deepEqual(h.states.at(-1),{user:null,loading:false});h.c.dispose();
});
