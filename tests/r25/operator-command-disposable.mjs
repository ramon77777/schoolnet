import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {testOperatorAPI} from "./operator-api-disposable.mjs";
export function testOperatorCommand({exec,owner,asRole,claims,q,lit,school,cid,bid,mode,sha,content,wrong}){
 const n="schoolnet_private.",pending=n+"school_bulletin_publication_pending_events",events=n+"school_bulletin_publication_final_events",receipts=n+"school_bulletin_publication_receipts",commands=n+"school_bulletin_r25_simplified_commands";
 exec(readFileSync("supabase/proposals/r25d2a_operator_command_CANDIDATE_ONLY.sql","utf8"));
 exec(readFileSync("supabase/proposals/r25f2c2c3a_revision_publication_controls_CANDIDATE_ONLY.sql","utf8"));
 const controls="SELECT schoolnet_private.r25_operator_controls("+[school,cid,lit(bid)].join(",")+")";
 const control=who=>JSON.parse(exec(owner(who,controls)));
 const active=c=>Object.keys(c.capabilities).filter(k=>c.capabilities[k]);
 const byteLength=Number(exec("SELECT octet_length("+content+")"));
 const ctl=control(7);
 assert.equal(ctl.mode,mode);assert.equal(ctl.status,"ready");assert.equal(ctl.sha256,sha);assert.equal(ctl.bytes,byteLength);
 assert.equal(ctl.latestPendingId,null);assert.equal(ctl.publicationId,null);assert.equal(ctl.specimenOnly,true);
 assert.deepEqual(active(ctl),mode==="simplified"?["publish"]:[]);
 if(mode==="advanced"){assert.deepEqual(active(control(40)),["authorize"]);assert.deepEqual(active(control(41)),[]);}
 else exec(owner(40,controls),/R25_OPERATOR_DENIED/);
 exec(owner(6,controls),/R25_CONFIG_DENIED|R25_OPERATOR_DENIED/);
 exec(owner(8,controls),/R25_OPERATOR_DENIED/);
 exec(asRole(7,controls),/42501/);
 const command=(prev="NULL",key=q(70),digest=sha,body=content)=>"SELECT schoolnet_private.r25_publish_simplified("+[school,cid,lit(bid),prev,lit(digest),key,body].join(",")+")";
 exec(asRole(7,command()),/42501/);
 exec(owner(6,command()),/R25_CONFIG_DENIED|R25_BINDING_ACTOR/);
 exec(owner(8,command()),/R25_BINDING_ACTOR/);
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN pg_proc f JOIN pg_namespace s ON s.oid=f.pronamespace WHERE s.nspname='schoolnet_private' AND f.proname IN ('r25_issue_receipt_core','r25_publish_simplified','r25_operator_controls') AND has_function_privilege(r,f.oid,'EXECUTE')"),"0");
 assert.equal(exec("SELECT relrowsecurity FROM pg_class WHERE oid='"+commands+"'::regclass"),"t");
 assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r WHERE has_table_privilege(r,'"+commands+"','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(r,'"+commands+"','SELECT,INSERT,UPDATE,REFERENCES')"),"0");
 const count="SELECT jsonb_build_object('pending',(SELECT count(*) FROM "+pending+"),'final',(SELECT count(*) FROM "+events+"),'receipts',(SELECT count(*) FROM "+receipts+"),'commands',(SELECT count(*) FROM "+commands+"))";
 const empty=()=>assert.deepEqual(JSON.parse(exec(count)),{pending:0,final:0,receipts:0,commands:0});
 if(mode==="advanced"){
  exec(owner(7,command()),/R25_SIMPLE_MODE_DENIED/);exec(owner(40,command()),/R25_BINDING_ACTOR/);empty();
 }else{
  exec(owner(7,command(q(99))),/R25_TRANSITION_CHANGED/);
  exec(owner(7,command("NULL",q(70),"a".repeat(64))),/R25_EVIDENCE_DENIED/);
  exec(owner(7,command("NULL",q(70),sha,wrong)),/R25_FILE_MISMATCH/);
  empty();
  // Fail at final recomputation, after pending events and receipt were written.
  exec("BEGIN; UPDATE public.assessment_submissions SET score=15; "+claims(7)+command()+"; COMMIT;",/S4G6B_OBSOLETE_SOURCE/);empty();
  const first=JSON.parse(exec("BEGIN; "+claims(7)+command()+"; ROLLBACK;"));
  assert.equal(first.action,"published");assert.equal(first.replayed,false);assert.equal(first.bindingId,bid);
  const replay=JSON.parse(exec("BEGIN; "+claims(7)+command()+"; "+command()+"; ROLLBACK;"));
  assert.equal(replay.replayed,true);assert.equal(replay.action,"published");
  const tally=JSON.parse(exec("BEGIN; "+claims(7)+command()+"; "+command()+"; "+count+"; ROLLBACK;"));
  assert.deepEqual(tally,{pending:2,final:1,receipts:1,commands:1});
  const terminal=JSON.parse(exec("BEGIN; "+claims(7)+command()+"; "+controls+"; ROLLBACK;"));
  assert.equal(terminal.status,"published");assert.deepEqual(active(terminal),["withdraw"]);
  exec("BEGIN; "+claims(7)+command()+"; "+command("NULL",q(71))+"; COMMIT;",/R25_SIMPLE_REPLAY_CONFLICT/);
  exec("BEGIN; "+claims(7)+command()+"; "+command(q(99))+"; COMMIT;",/R25_SIMPLE_REPLAY_CONFLICT/);
  exec("BEGIN; "+claims(7)+command()+"; DELETE FROM "+commands+"; COMMIT;",/R25_CONFIG_IMMUTABLE/);
  empty();
  const authorize="SELECT schoolnet_private.r25_pending_transition("+[school,cid,lit(bid),"'authorize'","NULL",q(72),lit(sha),"NULL"].join(",")+")";
  const authorizeThen="SELECT schoolnet_private.r25_publish_simplified("+[school,cid,lit(bid),"(SELECT id FROM "+pending+" WHERE binding_id="+lit(bid)+" AND operation_key="+q(72)+")",lit(sha),q(73),content].join(",")+")";
  const resume=JSON.parse(exec("BEGIN; "+claims(7)+authorize+"; "+authorizeThen+"; "+count+"; ROLLBACK;"));
  assert.deepEqual(resume,{pending:2,final:1,receipts:1,commands:1});empty();
 }
 console.log("PASS R25 OPERATOR COMMAND: "+mode+", nominated controls, dormant ACL, atomic simplified command, replay and rollback, advanced separation");
 testOperatorAPI({exec,owner,claims,q,lit,school,cid,bid,mode,sha,content,wrong,control});
 return {controls,control,active};
}
