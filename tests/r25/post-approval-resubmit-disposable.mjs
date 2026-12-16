// CI-only: exercise the withdrawn approved revision -> real correction ->
// submitted next revision -> approved next revision in a rollback transaction.
// No fake snapshot, no replaced approved-source helper, no permanent grant.
import assert from "node:assert/strict";
export function testPostApprovalResubmit({exec,owner,claims,q,lit,school,cid,registered,ready,revision,bid,published,mode}){
 assert.equal(process.env.CI,"true");
 const n="schoolnet_private.",p="public.schoolnet_bulletin_r25_pedagogical_",args=school+","+lit(registered),version=3*revision,next=revision+1;
 const cases=n+"school_bulletin_v2_cases",snap=n+"school_bulletin_v2_snapshots",events=n+"school_bulletin_v2_events",binding=n+"school_bulletin_publication_bindings",grants=n+"school_bulletin_r25_family_grants",final=n+"school_bulletin_publication_final_events",artifacts=n+"school_bulletin_v2_pdf_artifacts",visas=n+"school_bulletin_v2_pilot_visas",reopen=n+"school_bulletin_r25_approval_reopenings";
 const funcs={read:"uuid,uuid",revision_read:"uuid,uuid,integer",appreciation_read:"uuid,uuid,uuid,uuid",appreciation_write:"uuid,uuid,uuid,uuid,text",council_write:"uuid,uuid,text,uuid,text,jsonb,text",revision_submit:"uuid,uuid,uuid,integer,text,text,text,boolean",revision_approve:"uuid,uuid,uuid,integer,integer,text,text"};
 const names=Object.entries(funcs).flatMap(([name,sig])=>[p+name+"("+sig+")",n+"r25_api_pedagogical_"+name+"("+sig+")"]);
 const setup="BEGIN; GRANT USAGE ON SCHEMA schoolnet_private TO authenticated; GRANT EXECUTE ON FUNCTION "+names.join(",")+" TO authenticated;";
 const acl=()=>assert.equal(exec("SELECT count(*) FROM unnest(ARRAY['anon','authenticated','service_role']) r CROSS JOIN unnest(ARRAY["+names.map(lit).join(",")+"]) f WHERE has_function_privilege(r,to_regprocedure(f),'EXECUTE')"),"0");
 const state=()=>exec("SELECT document_revision||':'||row_version||':'||state||':'||snapshot_id FROM "+cases+" WHERE id="+cid);
 const frozen=(table,where,order)=>"SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY "+order+"),'[]'::jsonb)::text FROM "+table+" t WHERE "+where;
 const saved=[
  frozen(snap,"r25_scope_id="+lit(registered),"document_revision"),
  frozen(events,"case_id="+cid,"to_version"),
  frozen(binding,"case_id="+cid,"document_revision"),
  frozen(final,"binding_id="+lit(bid),"created_at,id"),
  frozen(grants,"binding_id="+lit(bid),"id"),
  frozen(artifacts,"case_id="+cid,"document_revision"),
  frozen(visas,"artifact_id IN(SELECT id FROM "+artifacts+" WHERE case_id="+cid+")","id"),
  frozen(reopen,"case_id="+cid,"document_revision")
 ];
 const prior=saved.map(s=>exec(s)),originalState=state(),oldId=exec("SELECT snapshot_id FROM "+cases+" WHERE id="+cid);
 assert.equal(exec("SELECT count(*) FROM "+reopen+" WHERE case_id="+cid+" AND document_revision="+revision),"1");
 acl();
 const actor=n=>claims(n).replace(/^SELECT /,"PERFORM ");
 const check=(expr,code)=>"IF ("+expr+") IS DISTINCT FROM true THEN RAISE EXCEPTION 'QA_POST_APPROVAL_"+code+"'; END IF;";
 const deny=(sql,code)=>"BEGIN PERFORM "+sql+"; RAISE EXCEPTION 'QA_POST_APPROVAL_ACCEPTED_"+code+"'; EXCEPTION WHEN SQLSTATE '42501' OR SQLSTATE 'PT409' OR SQLSTATE '22023' THEN NULL; END;";
 const read=p+"revision_read("+args+",NULL)",general=p+"appreciation_read("+args+",NULL,NULL)",detail=p+"read("+args+")";
 const submit=(digest="r->>'liveDigest'",ack="true",v=version,key="'qa-post-approval-submit'")=>p+"revision_submit("+args+","+cid+","+v+","+lit(ready.digest)+","+digest+","+key+","+ack+")";
 const approve=(digest="r->>'submittedDigest'",rev=next,v=version+2,key="'qa-post-approval-approve'")=>p+"revision_approve("+args+","+cid+","+rev+","+v+","+key+","+digest+")";
 const proc=`DO $qa$
 DECLARE r jsonb; j jsonb; original jsonb; g jsonb; d jsonb; co jsonb; ev uuid; digest text; live_digest text; historical jsonb;
 BEGIN
 ${actor(6)}
 original:=${read};
 ${check("original->>'caseState'='approved' AND (original->>'caseVersion')::int="+version+" AND (original->>'canPrepare')::boolean AND NOT (original->>'canResubmit')::boolean","REOPENED")}
 ${check("(("+general+")->>'canWrite')::boolean","WRITE_ENABLED")}
 ${deny(submit(lit(ready.digest)),"UNCHANGED")}
 ${actor(7)}
 ${deny(submit(lit(ready.digest)),"APPROVER_CANNOT_SUBMIT")}
 ${actor(6)}
 g:=${general};
 j:=${p}appreciation_write(${args},NULL,(g->'current'->>'eventId')::uuid,'QA synthèse corrigée après publication R${revision}');
 r:=${read};
 ${check("r->'council'->>'state'='stale' AND NOT (r->>'canResubmit')::boolean AND r->'frozenPreview'=original->'frozenPreview'","STALE_COUNCIL")}
 ${deny(submit(),"UNCONFIRMED_COUNCIL")}
 d:=r->'council'->'decision';
 ${actor(7)}
 co:=${read};
 j:=${p}council_write(${args},'returned',(co->'council'->>'eventId')::uuid,NULL,NULL,'QA conseil à reconfirmer après publication');
 ev:=(j->>'eventId')::uuid;
 ${actor(6)}
 co:=${read};digest:=co->'council'->>'expectedDigest';
 j:=${p}council_write(${args},'proposed',ev,digest,d,NULL);ev:=(j->>'eventId')::uuid;
 ${actor(7)}
 co:=${read};digest:=co->'council'->>'expectedDigest';
 j:=${p}council_write(${args},'confirmed',ev,digest,NULL,NULL);
 ${actor(6)}
 r:=${read};live_digest:=r->>'liveDigest';
 ${check("(r->>'canResubmit')::boolean AND live_digest<>r->>'submittedDigest' AND r->'frozenPreview'=original->'frozenPreview'","READY")}
 ${deny(submit("live_digest","false"),"ATTENDANCE_ACK")}
 ${deny(submit("live_digest","true",version-1),"STALE_VERSION")}
 ${deny(submit("repeat('f',64)"),"STALE_DIGEST")}
 j:=${submit("live_digest")};
 ${check("j->>'state'='submitted' AND (j->>'documentRevision')::int="+next+" AND (j->>'version')::int="+(version+2)+" AND NOT (j->>'replayed')::boolean","SUBMITTED")}
 ${check("("+submit("live_digest")+"->>'replayed')::boolean","REPLAY_SUBMISSION")}
 ${deny(submit("live_digest","true",version,"'qa-different-resubmit'"),"SECOND_SUBMIT")}
 r:=${read};historical:=${p}revision_read(${args},${revision});
 ${check("r->'events'->"+version+"->>'action'='revision_started' AND r->'events'->"+version+"->>'fromState'='approved' AND jsonb_array_length(r->'events')="+(version+2)+" AND historical->'frozenPreview'=original->'frozenPreview' AND historical->>'selectedDigest'=original->>'selectedDigest' AND NOT (r->>'canPrepare')::boolean","CHAIN")}
 j:=${detail};${check("j->>'caseState'='submitted' AND j->'preview'=r->'frozenPreview' AND NOT (j->>'canSubmit')::boolean","DETAIL_FROZEN")}
 ${deny(p+"appreciation_write("+args+",NULL,NULL,'QA forbidden after resubmit')","EDIT_AFTER_SUBMIT")}
 ${deny(approve(),"TEACHER_NO_APPROVAL")}
 ${actor(7)}
 r:=${read};
 ${check("(r->>'canApprove')::boolean AND NOT ("+p+"revision_read("+args+","+revision+")->>'canApprove')::boolean","EXACT_APPROVAL")}
 ${deny(approve("r->>'submittedDigest'",revision,version-1),"HISTORICAL_APPROVAL")}
 ${deny(approve("repeat('a',64)"),"WRONG_APPROVAL_DIGEST")}
 j:=${approve()};
 ${check("j->>'state'='approved' AND (j->>'documentRevision')::int="+next+" AND (j->>'version')::int="+(version+3),"NEXT_APPROVED")}
 ${check("("+approve()+"->>'replayed')::boolean","REPLAY_APPROVAL")}
 r:=${read};
 ${check("r->>'caseState'='approved' AND NOT (r->>'canPrepare')::boolean AND jsonb_array_length(r->'events')="+(version+3)+" AND jsonb_array_length(r->'revisions')="+next,"NEXT_FROZEN")}
 END $qa$;`;
 // SQL statements after RESET ROLE verify the historical rows and access
 // grants themselves, not merely the projection returned by the API.
 const expectedOld=[saved[0].replace("r25_scope_id="+lit(registered),"r25_scope_id="+lit(registered)+" AND document_revision<="+revision),saved[1].replace("case_id="+cid,"case_id="+cid+" AND to_version<="+version),...saved.slice(2)];
 const verify="SELECT jsonb_build_object('old',jsonb_build_array("+expectedOld.map(s=>"("+s+")::jsonb").join(",")+"),'state',(SELECT document_revision||':'||row_version||':'||state FROM "+cases+" WHERE id="+cid+"),'previousSnapshot',(SELECT id FROM "+snap+" WHERE r25_scope_id="+lit(registered)+" AND document_revision="+revision+"),'approval',(SELECT approver_id FROM "+cases+" WHERE id="+cid+"),'newBindingCount',(SELECT count(*) FROM "+binding+" WHERE case_id="+cid+" AND document_revision="+next+"),'family',(SELECT "+n+"r25_family_list()))";
 const result=JSON.parse(exec(setup+" SET LOCAL ROLE authenticated; "+proc+" SET CONSTRAINTS ALL IMMEDIATE; RESET ROLE; "+claims(5)+verify+"; ROLLBACK;"));
 assert.deepEqual(result.old,prior.map(JSON.parse));assert.equal(result.state,next+":"+(version+3)+":approved");assert.equal(result.previousSnapshot,oldId);assert.equal(result.approval,q(7).slice(1,-1));assert.equal(result.newBindingCount,0);assert.deepEqual(result.family,[]);
 // The original publication remains unavailable to both family roles
 // and no new family grant is minted by the next revision.
 for(const who of [5,9]){
  exec(owner(who,"SELECT "+n+"r25_family_download_proof("+cid+","+lit(published.eventId)+")"),/R25_FAMILY_UNAVAILABLE/);
  assert.deepEqual(JSON.parse(exec(owner(who,"SELECT "+n+"r25_family_list()"))),[]);
 }
 assert.equal(state(),originalState);assert.deepEqual(saved.map(s=>exec(s)),prior);acl();
 console.log("PASS R25 POST-APPROVAL RESUBMISSION: R"+revision+" -> R"+next+", "+mode+", real correction/council, exact approval, historical rows and family rights immutable; rolled back");
}
