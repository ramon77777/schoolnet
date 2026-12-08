// PostgreSQL lock contract, disposable CI service only. No Schoolnet data or credentials.
import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {spawn,spawnSync} from "node:child_process";
import {once} from "node:events";
const id=process.env.SCHOOLNET_LOCK_QA_CONTAINER;
assert.equal(process.env.CI,"true");
assert.match(id??"",/^[a-f0-9]{64}$/);
const inspect=spawnSync("docker",["inspect","--format","{{.Config.Image}}",id],{encoding:"utf8",timeout:10000});
assert.equal(inspect.status,0);assert.equal(inspect.stdout.trim(),"postgres:17.6");
const db="schoolnet_lock_qa";
const args=["exec","-i",id,"psql","-X","-At","-U","postgres","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose"];
const run=(sql,database=db)=>spawnSync("docker",[...args,"-d",database],{input:sql,encoding:"utf8",timeout:12000});
const ok=(sql,database=db)=>{const r=run(sql,database);assert.equal(r.status,0,r.stderr);return r.stdout.trim();};
const candidate=readFileSync("supabase/proposals/s4g6b25b_integrated_professional_pdf_CANDIDATE_ONLY.sql","utf8");
const helper=candidate.match(/CREATE FUNCTION schoolnet_private\.s4g6b25_lock_sources\(\)[\s\S]*?END \$f\$;/)?.[0];
assert.ok(helper);
const tables=helper.match(/LOCK TABLE ([\s\S]*?) IN SHARE MODE NOWAIT;/)?.[1].split(",").map(x=>x.trim());
assert.equal(tables?.length,29);
assert.equal(new Set(tables).size,tables.length);
assert.ok(tables.every(x=>/^(public|schoolnet_private)\.[a-z][a-z0-9_]*$/.test(x)));
const holders=new Set();
async function hold(sql){
 const child=spawn("docker",[...args,"-d",db],{stdio:["pipe","pipe","pipe"]});
 holders.add(child);let data="",errors="";
 child.stderr.on("data",b=>{errors+=String(b);});
 await new Promise((resolve,reject)=>{
  const timer=setTimeout(()=>reject(Error("HOLDER_TIMEOUT "+errors)),10000);
  const end=()=>{clearTimeout(timer);reject(Error("HOLDER_EXIT "+errors));};
  child.once("exit",end);child.once("error",end);
  child.stdout.on("data",b=>{data+=String(b);if(data.includes("B25_HOLDER_READY")){clearTimeout(timer);child.removeListener("exit",end);child.removeListener("error",end);resolve();}});
  child.stdin.write("BEGIN;\n"+sql+"\nSELECT 'B25_HOLDER_READY';\n");
 }).catch(e=>{child.kill();throw e;});
 return async()=>{const finished=once(child,"exit");child.stdin.end("ROLLBACK;\n");const [status]=await finished;holders.delete(child);assert.equal(status,0,errors);};
}
test("B2.5-B source barrier rejects concurrent source writes and releases on rollback",async t=>{
 t.after(()=>{for(const child of holders){child.stdin.destroy();child.kill();}});
 ok("CREATE DATABASE "+db+";","postgres");
 ok("CREATE SCHEMA schoolnet_private;\n"+tables.map(x=>"CREATE TABLE "+x+" (id integer);").join("\n")+"\n"+helper);
 for(const table of tables)await t.test("in-flight source writer: "+table,async()=>{
  const release=await hold("INSERT INTO "+table+" VALUES(1);");
  try{
   const r=run("BEGIN; SELECT schoolnet_private.s4g6b25_lock_sources(); COMMIT;");
   assert.notEqual(r.status,0);assert.match(r.stderr,/PT409.*S4G6B25_SOURCE_BUSY_RETRY/);
  }finally{await release();}
 });
 await t.test("freeze blocks independent note, attendance, visa, council, membership and identity writers",async()=>{
  const release=await hold("SELECT schoolnet_private.s4g6b25_lock_sources();");
  try{
   for(const table of ["public.assessment_submissions","public.attendance_records","schoolnet_private.school_bulletin_v2_subject_visa_events","schoolnet_private.school_bulletin_v2_council_events","public.schoolnet_school_memberships","schoolnet_private.school_student_identity_events"]){
    const r=run("BEGIN; SET LOCAL lock_timeout='250ms'; INSERT INTO "+table+" VALUES(1); COMMIT;");
    assert.notEqual(r.status,0);assert.match(r.stderr,/55P03/);
   }
  }finally{await release();}
 });
 await t.test("locks are released and wrong isolation is rejected",()=>{
  for(const table of tables)assert.equal(ok("SELECT count(*) FROM "+table+";"),"0");
  ok("BEGIN; SELECT schoolnet_private.s4g6b25_lock_sources(); COMMIT;");
  const r=run("BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT schoolnet_private.s4g6b25_lock_sources(); COMMIT;");
  assert.notEqual(r.status,0);assert.match(r.stderr,/PT409.*S4G6B25_ISOLATION_REQUIRED/);
  ok("BEGIN; INSERT INTO public.assessment_submissions VALUES(2); ROLLBACK;");
 });
});
