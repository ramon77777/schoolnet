// The approval reopening authorization is tested under the actual original
// authenticated role/session. All grants and the unbound/abandoned probes
// are rolled back. The withdrawn case is retained in the disposable fixture.
import assert from "node:assert/strict";
export function reopenProbe({exec,claims,q,lit,school,cid,registered,ready,revision,configurationId,mode}){
 const n="schoolnet_private.",r=n+"school_bulletin_r25_approval_reopenings",c=n+"school_bulletin_v2_cases",x=n+"school_bulletin_v2_snapshots",e=n+"school_bulletin_publication_final_events";
 const sig="(uuid,uuid,uuid,integer,text,uuid,uuid,uuid,uuid,text)",api="public.schoolnet_bulletin_r25_pedagogical_approval_reopen",priv=n+"r25_api_pedagogical_approval_reopen",version=3*revision,why="QA erreur après approbation";
 const setup="BEGIN; GRANT USAGE ON SCHEMA schoolnet_private TO authenticated; GRANT EXECUTE ON FUNCTION "+api+sig+","+priv+sig+" TO authenticated;";
 const as=(who,sql)=>" SET LOCAL ROLE authenticated; "+claims(who)+sql+"; RESET ROLE;";
 const call=({binding=null,abandoned=null,withdrawn=null,key=90,reason=why,digest=ready.digest,cv=version,scope=registered,sch=school}={})=>"SELECT "+api+"("+[sch,lit(scope),cid,cv,lit(digest),binding?lit(binding):"NULL",abandoned?lit(abandoned):"NULL",withdrawn?lit(withdrawn):"NULL",q(key),lit(reason)].join(",")+")";
 const run=(who,args,denial)=>exec(setup+as(who,call(args))+" ROLLBACK;",denial);
 const cnt=()=>exec("SELECT count(*) FROM "+r);
 const state=()=>exec("SELECT row_version||':'||document_revision||':'||state||':'||snapshot_id FROM "+c+" WHERE id="+cid);
 const snapshots=()=>exec("SELECT jsonb_agg(to_jsonb(x) ORDER BY document_revision)::text FROM "+x+" x WHERE r25_scope_id="+lit(registered));
 const initialState=state(),initialSnapshots=snapshots();
 let retained=null;
 const unchanged=()=>{assert.equal(state(),initialState);assert.equal(snapshots(),initialSnapshots);};
 const acl=()=>{
  assert.equal(exec("SELECT relrowsecurity FROM pg_class WHERE oid='"+r+"'::regclass"),"t");
  assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) a WHERE has_table_privilege(a,'"+r+"','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR has_any_column_privilege(a,'"+r+"','SELECT,INSERT,UPDATE,REFERENCES')"),"0");
  assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) a CROSS JOIN unnest(ARRAY['"+api+sig+"','"+priv+sig+"']) f WHERE has_function_privilege(a,to_regprocedure(f),'EXECUTE')"),"0");
 };
 const proof=()=> "SELECT "+n+"r25_pdf_scope_for_case("+cid+","+lit(configurationId)+")";
 const publication=()=> "SELECT "+n+"r25_revision_publication_scope("+cid+","+lit(configurationId)+")";
 const bind=()=> "SELECT "+n+"r25_bind_case("+[school,cid,version,1,q(mode==="simplified"?7:40),q(mode==="simplified"?7:41),lit("QA interdit après réouverture")].join(",")+")";
 function confirm(v,kind){
  assert.equal(v.scopeId,registered);assert.equal(v.documentRevision,revision);assert.equal(v.caseVersion,version);
  assert.equal(v.publicationState,kind);assert.equal(v.specimenOnly,true);assert.match(v.authorizationId,/^[a-f0-9-]{36}$/);
 }
 return {
  unbound(){
   acl();assert.equal(cnt(),"0");exec("BEGIN; "+as(7,call())+" ROLLBACK;",/42501/);
   for(const who of [5,6,8,9])run(who,{},/R25_PED_API_DENIED/);
   run(7,{cv:version-1},/R25_REOPEN_CASE_CHANGED/);run(7,{digest:"f".repeat(64)},/R25_REOPEN_SOURCE_CHANGED/);
   run(7,{scope:q(99).slice(1,-1)},/R25_PED_API_DENIED/);run(7,{sch:q(99)},/R25_PED_API_DENIED/);
   run(7,{reason:"x"},/R25_REOPEN_INVALID/);run(7,{binding:q(99).slice(1,-1)},/R25_REOPEN_CIRCUIT_CHANGED/);
   const first=JSON.parse(run(7,{}));confirm(first,"unbound");assert.equal(first.replayed,false);
   const replay=JSON.parse(exec(setup+as(7,call())+as(7,call())+" ROLLBACK;"));confirm(replay,"unbound");assert.equal(replay.replayed,true);
   exec(setup+as(7,call())+as(7,call({key:91}))+" ROLLBACK;",/R25_REOPEN_KEY_CONFLICT/);
   exec(setup+as(7,call())+as(7,call({reason:"QA autre motif"}))+" ROLLBACK;",/R25_REOPEN_KEY_CONFLICT/);
   exec(setup+as(7,call())+claims(7)+proof()+"; ROLLBACK;",/R25_APPROVAL_REOPENED/);
   exec(setup+as(7,call())+claims(8)+publication()+"; ROLLBACK;",/R25_APPROVAL_REOPENED/);
   exec(setup+as(7,call())+" DELETE FROM "+r+"; ROLLBACK;",/R25_CONFIG_IMMUTABLE/);
   exec(setup+as(7,call())+" UPDATE "+r+" SET reason='QA changement'; ROLLBACK;",/R25_CONFIG_IMMUTABLE/);
   exec(setup+as(7,call())+" TRUNCATE "+r+"; ROLLBACK;",/R25_CONFIG_IMMUTABLE/);
   // Opening a new binding for the frozen revision must fail, even if
   // the PDF is not yet prepared. The normal path is re-tested below.
   exec(setup+as(7,call())+claims(8)+bind()+"; ROLLBACK;",/R25_APPROVAL_REOPENED/);
   const writer="SELECT "+n+"r25_ped_writer_scope(s.school_id,s.period_id,s.class_id,s.student_id,'teacher',true) FROM "+n+"school_bulletin_r25_pedagogical_scopes s WHERE s.id="+lit(registered);
   exec("BEGIN; "+claims(6)+writer+"; ROLLBACK;",/R25_PED_CASE_ALREADY_SUBMITTED/);
   exec(setup+as(7,call())+claims(6)+writer+"; ROLLBACK;");
   assert.equal(cnt(),"0");unchanged();acl();
  },
  pending(bid){
   run(7,{},/R25_REOPEN_CIRCUIT_CHANGED/);
   run(7,{binding:bid},/R25_REOPEN_ABANDON_REQUIRED/);
   const abandon="SELECT "+n+"r25_pending_transition("+[school,cid,lit(bid),"'abandon'","NULL",q(91),"NULL",lit("QA abandon avant révision")].join(",")+")";
   // Read the exact event ID from the same rollback transaction.
   const cmd=call({binding:bid,abandoned:"00000000-0000-4000-8000-000000000099"}).replace(lit("00000000-0000-4000-8000-000000000099"),"(SELECT (current_setting('qa.abandoned'))::uuid)");
   const transaction=setup+claims(8)+"SELECT set_config('qa.abandoned',("+abandon.slice(7)+")->>'eventId',true);";
   const row=JSON.parse(exec(transaction+as(7,cmd)+" ROLLBACK;"));confirm(row,"abandoned");
   const writer="SELECT "+n+"r25_ped_writer_scope(s.school_id,s.period_id,s.class_id,s.student_id,'teacher',true) FROM "+n+"school_bulletin_r25_pedagogical_scopes s WHERE s.id="+lit(registered);
   exec(transaction+as(7,cmd)+claims(6)+writer+"; ROLLBACK;");
   exec(transaction+as(7,call({binding:bid,abandoned:q(99).slice(1,-1)}))+" ROLLBACK;",/R25_REOPEN_CIRCUIT_CHANGED/);
   assert.equal(cnt(),"0");unchanged();acl();
  },
  published(bid,event){
   run(7,{binding:bid,withdrawn:event},/R25_REOPEN_WITHDRAW_REQUIRED/);
   assert.equal(cnt(),"0");unchanged();
  },
  withdrawn(bid){
   const id=exec("SELECT id FROM "+e+" WHERE binding_id="+lit(bid)+" AND action='withdrawn'");
   run(7,{binding:bid},/R25_REOPEN_CIRCUIT_CHANGED/);
   run(7,{binding:bid,withdrawn:q(99).slice(1,-1)},/R25_REOPEN_CIRCUIT_CHANGED/);
   run(8,{binding:bid,withdrawn:id},/R25_PED_API_DENIED/);
   const args={binding:bid,withdrawn:id};
   const hadUsage=exec("SELECT has_schema_privilege('authenticated','schoolnet_private','USAGE')")==="t";
   const row=JSON.parse(exec(setup+as(7,call(args))+" REVOKE EXECUTE ON FUNCTION "+api+sig+","+priv+sig+" FROM authenticated;"+(hadUsage?"":" REVOKE USAGE ON SCHEMA schoolnet_private FROM authenticated;")+" COMMIT;"));confirm(row,"withdrawn");assert.equal(row.replayed,false);
   retained=args;assert.equal(cnt(),"1");const replay=JSON.parse(run(7,args));confirm(replay,"withdrawn");assert.equal(replay.authorizationId,row.authorizationId);assert.equal(replay.replayed,true);
   exec("BEGIN; "+claims(7)+proof()+"; ROLLBACK;",/R25_APPROVAL_REOPENED/);
   const stored=JSON.parse(exec("SELECT jsonb_build_object('caseVersion',case_version,'documentRevision',document_revision,'digest',source_digest,'bindingId',binding_id,'withdrawnId',withdrawn_event_id,'reason',reason) FROM "+r));
   assert.deepEqual(stored,{caseVersion:version,documentRevision:revision,digest:ready.digest,bindingId:bid,withdrawnId:id,reason:why});
   unchanged();acl();
   console.log("PASS R25 post-approval reopening: R"+revision+", "+mode+", unbound/abandoned/withdrawn, exact actor/version/digest, immutable authorization, no automatic withdrawal, PDF/publication freeze");
  },
  closed(){
   assert.ok(retained);run(7,retained,/R25_PED_SCOPE_DENIED|R25_PED_API_DENIED/);
   assert.equal(cnt(),"1");unchanged();acl();
  }
 };
}
