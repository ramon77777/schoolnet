// Isolated alternate path: R1 -> requested correction -> R2 -> refused.
 // Successful mutations use original-session SQL in one rolled-back transaction.
 // The shared fixture still exercises real PostgREST reads and negative checks.
import assert from "node:assert/strict";
import {testRevisionPdfRender} from "./revision-pdf-render-disposable.mjs";
export async function testRevisionSubmission({exec,claims,lit,q,school,registered,cid,ready,cmd,denyPed,pedReject,core}){
 const readArgs={p_revision:null},base={p_case:cid.slice(1,-1),p_version:2,p_digest:ready.digest,p_action:"correction_requested",p_key:"qa-rev-return",p_reason:"QA corriger la synthèse"};
 const first=await cmd(7,"revision_read",readArgs),teacher=await cmd(6,"revision_read",readArgs);
 assert.equal(first.documentRevision,1);assert.equal(first.caseVersion,2);assert.equal(first.canDecide,true);assert.equal(first.canApprove,false);assert.equal(first.canPrepare,false);assert.deepEqual(first.frozenPreview,ready.source);
 assert.equal(teacher.canDecide,false);assert.equal(teacher.canResubmit,false);assert.equal(first.events.length,2);assert.equal(first.revisions.length,1);
 const approvalArgs={p_case:base.p_case,p_revision:2,p_version:5,p_key:"qa-revision-approve",p_expected_digest:ready.digest};
 await denyPed(6,"revision_approve",approvalArgs);
 await denyPed(7,"revision_approve",approvalArgs);
 await denyPed(7,"revision_approve",{...approvalArgs,p_revision:1,p_version:2});
 await denyPed(7,"revision_approve",{...approvalArgs,p_case:q(99).slice(1,-1)});
 await denyPed(6,"revision_decide",base);
 await denyPed(7,"revision_decide",{...base,p_reason:"x"});
 await denyPed(7,"revision_decide",{...base,p_digest:"a".repeat(64)});
 await denyPed(7,"revision_decide",{...base,p_case:q(99).slice(1,-1)});
 await denyPed(7,"revision_decide",{...base,p_version:1});
 await denyPed(7,"revision_read",{p_revision:2});
 await pedReject(7,"revision_read",{...core,p_school:q(26).slice(1,-1),p_revision:null});
 const frozenId=exec("SELECT snapshot_id FROM schoolnet_private.school_bulletin_v2_cases WHERE id="+cid);
 const before=exec("SELECT source_projection::text FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id="+lit(frozenId));
 const p="public.schoolnet_bulletin_r25_pedagogical_",args=[school,lit(registered)].join(","),dargs=[args,cid,2,lit(ready.digest)].join(",");
 const actor=n=>claims(n).replace(/^SELECT /,"PERFORM ");
 const check=(expr,code)=>"IF ("+expr+") IS DISTINCT FROM true THEN RAISE EXCEPTION 'QA_REV_"+code+"'; END IF;";
 const denial=(sql,code)=>"BEGIN PERFORM "+sql+"; RAISE EXCEPTION 'QA_REV_ACCEPTED_"+code+"'; EXCEPTION WHEN SQLSTATE '42501' OR SQLSTATE 'PT409' OR SQLSTATE '22023' THEN NULL; END;";
 const decision=p+"revision_decide("+dargs+",'correction_requested','qa-rev-return','QA corriger la synthèse')";
 const read=p+"revision_read("+args+",NULL)";
 const general=p+"appreciation_read("+args+",NULL,NULL)";
 const preparation=p+"read("+args+")";
 const approve=(revision="2",version="5",digest="r->>'submittedDigest'",key="'qa-revision-approve'")=>p+"revision_approve("+args+","+cid+","+revision+","+version+","+key+","+digest+")";
 const submit=(digest="r->>'liveDigest'",ack="true")=>p+"revision_submit("+args+","+cid+",3,"+lit(ready.digest)+","+digest+",'qa-revision-submit',"+ack+")";
 // No role spoofing: all commands go through public invoker wrappers and the
 // original fixture's authenticated user claims. No successful changes commit.
 const procedure=`DO $qa$
 DECLARE r jsonb; j jsonb; original jsonb; g jsonb; decision jsonb; co jsonb; ev uuid; digest text; old_revision jsonb;
 BEGIN
 ${actor(7)}
 original:=${read};
 j:=${decision};
 ${check("j->>'state'='correction_requested' AND (j->>'version')::int=3 AND (j->>'documentRevision')::int=1","RETURN")}
 ${check("("+decision+"->>'replayed')::boolean","REPLAY_RETURN")}
 ${denial(p+"revision_decide("+dargs+",'correction_requested','qa-rev-return','QA motif différent')","KEY_CONFLICT")}
 ${actor(6)}
 r:=${read};
 ${check("(r->>'canPrepare')::boolean AND NOT (r->>'canResubmit')::boolean AND r->'frozenPreview'=original->'frozenPreview'","EDIT_ONLY")}
 j:=${preparation};
 ${check("j->>'caseState'='correction_requested' AND (j->>'caseVersion')::int=3 AND j->'preview'=original->'frozenPreview' AND j->'subjects'=r->'subjects'","PREPARATION_READ")}
 ${denial(submit(lit(ready.digest)),"UNCHANGED")}
 g:=${general};
 ${check("(g->>'canWrite')::boolean","GENERAL_UNLOCK")}
 j:=${p}appreciation_write(${args},NULL,(g->'current'->>'eventId')::uuid,'QA nouvelle synthèse révision');
 r:=${read};
 ${check("r->'council'->>'state'='stale' AND NOT (r->>'canResubmit')::boolean","STALE_COUNCIL")}
 decision:=r->'council'->'decision';
 ${actor(7)}
 co:=${read};
 j:=${p}council_write(${args},'returned',(co->'council'->>'eventId')::uuid,NULL,NULL,'QA conseil à reconfirmer');
 ev:=(j->>'eventId')::uuid;
 ${actor(6)}
 co:=${read};digest:=co->'council'->>'expectedDigest';
 j:=${p}council_write(${args},'proposed',ev,digest,decision,NULL);
 ev:=(j->>'eventId')::uuid;
 ${actor(7)}
 co:=${read};digest:=co->'council'->>'expectedDigest';
 j:=${p}council_write(${args},'confirmed',ev,digest,NULL,NULL);
 ${actor(6)}
 r:=${read};
 ${check("(r->>'canResubmit')::boolean AND r->>'liveDigest'<>r->>'submittedDigest' AND r->'frozenPreview'=original->'frozenPreview'","READY")}
 ${denial(submit("r->>'liveDigest'","false"),"ACK")}
 j:=${submit()};
 ${check("j->>'state'='submitted' AND (j->>'version')::int=5 AND (j->>'documentRevision')::int=2","R2_SUBMIT")}
 ${check("("+submit()+"->>'replayed')::boolean","REPLAY_SUBMIT")}
 r:=${read};old_revision:=${p}revision_read(${args},1);
 ${check("(r->>'documentRevision')::int=2 AND (r->>'selectedRevision')::int=2 AND NOT (r->>'canPrepare')::boolean AND jsonb_array_length(r->'revisions')=2 AND jsonb_array_length(r->'events')=5 AND r->'frozenPreview'<>original->'frozenPreview' AND old_revision->'frozenPreview'=original->'frozenPreview' AND old_revision->>'selectedDigest'=original->>'selectedDigest'","IMMUTABLE_R1")}
 ${check("NOT ("+general+"->>'canWrite')::boolean","R2_LOCK")}
 j:=${preparation};
 ${check("j->>'caseState'='submitted' AND (j->>'caseVersion')::int=5 AND NOT (j->>'canSubmit')::boolean AND j->'preview'=r->'frozenPreview'","R2_DETAIL")}
 ${denial(p+"appreciation_write("+args+",NULL,NULL,'QA forbidden')","R2_WRITE")}
 ${check("NOT (r->>'canApprove')::boolean","TEACHER_NO_APPROVAL")}
 ${denial(approve(),"TEACHER_APPROVAL_DENIED")}
 ${actor(7)}
 ${denial(p+"approve("+args+","+cid+",5,'qa-revised-approval',r->>'submittedDigest')","R2_APPROVAL_BLOCKED")}
 r:=${read};
 ${check("(r->>'canApprove')::boolean","R2_APPROVABLE")}
 ${check("NOT ("+p+"revision_read("+args+",1)->>'canApprove')::boolean","OLD_REVISION_NOT_APPROVABLE")}
 ${denial(approve("1"),"OLD_REVISION")}
 ${denial(approve("2","4"),"OLD_VERSION")}
 ${denial(approve("2","5","repeat('a',64)"),"BAD_DIGEST")}
 -- Exercise the positive approval then roll it back in a subtransaction,
 -- preserving the existing refusal path and the full R1 integration fixture.
 BEGIN
 j:=${approve()};
 ${check("j->>'state'='approved' AND (j->>'version')::int=6 AND (j->>'documentRevision')::int=2 AND NOT (j->>'replayed')::boolean","APPROVED_R2")}
 ${check("("+approve()+"->>'replayed')::boolean","REPLAY_APPROVAL")}
 ${denial(approve("2","5","r->>'submittedDigest'","'qa-different-approval'"),"SECOND_APPROVAL")}
 r:=${read};
 ${check("r->>'caseState'='approved' AND NOT (r->>'canApprove')::boolean AND NOT (r->>'canPrepare')::boolean AND jsonb_array_length(r->'events')=6 AND r->'events'->5->>'action'='approval_granted'","APPROVED_CHAIN")}
 SET CONSTRAINTS ALL IMMEDIATE;
 RAISE EXCEPTION 'QA_ROLLBACK_APPROVAL' USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN IF SQLERRM<>'QA_ROLLBACK_APPROVAL' THEN RAISE;END IF;
 END;
 r:=${read};
 j:=${p}revision_decide(${args},${cid},5,r->>'submittedDigest','approval_refused','qa-rev-refusal','QA révision refusée');
 ${check("j->>'state'='refused' AND (j->>'version')::int=6","REFUSAL")}
 ${actor(6)}
 r:=${read};
 ${check("(r->>'canPrepare')::boolean AND NOT (r->>'canResubmit')::boolean AND jsonb_array_length(r->'events')=6","REFUSAL_REVIEW")}
 END $qa$;`;
 exec("BEGIN; SET LOCAL ROLE authenticated; "+procedure+" SET CONSTRAINTS ALL IMMEDIATE; RESET ROLE; SELECT count(*) FROM schoolnet_private.school_bulletin_v2_snapshots WHERE r25_scope_id="+lit(registered)+"; ROLLBACK;");
 // Re-execute the same authorized R2 path, retaining the approved case
 // only within this transaction, then export its exact frozen source for
 // deterministic renderer checks. No fixture-level substitution.
 const marker=" -- Exercise the positive approval";
 assert.ok(procedure.includes(marker));
 const approvedProcedure=procedure.slice(0,procedure.indexOf(marker))+` j:=${approve()};\n ${check("j->>'state'='approved' AND (j->>'documentRevision')::int=2 AND (j->>'version')::int=6","PDF_APPROVAL")}\n END $qa$;`;
 const verified=JSON.parse(exec("BEGIN; SET LOCAL ROLE authenticated; "+approvedProcedure+" SET CONSTRAINTS ALL IMMEDIATE; RESET ROLE; SELECT jsonb_build_object('source',schoolnet_private.r25_verify_approved_source(c.id),'expected',jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,'studentId',c.student_id,'snapshotId',x.id,'sourceDigest',x.source_digest,'documentRevision',x.document_revision),'sourceText',x.source_projection::text) FROM schoolnet_private.school_bulletin_v2_cases c JOIN schoolnet_private.school_bulletin_v2_snapshots x ON x.id=c.snapshot_id AND x.r25_scope_id=c.r25_scope_id WHERE c.id="+cid+" AND c.state='approved'; ROLLBACK;"));
 testRevisionPdfRender(verified,ready.digest);
 assert.equal(exec("SELECT state||':'||row_version||':'||document_revision FROM schoolnet_private.school_bulletin_v2_cases WHERE id="+cid),"submitted:2:1");
 assert.equal(exec("SELECT source_projection::text FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id="+lit(frozenId)),before);
 assert.equal(exec("SELECT count(*) FROM schoolnet_private.school_bulletin_v2_snapshots WHERE r25_scope_id="+lit(registered)),"1");
 // Physical case transition without a causal event must fail at constraint time.
 exec("BEGIN; "+claims(7)+"UPDATE schoolnet_private.school_bulletin_v2_cases SET state='correction_requested',row_version=3,updated_at=clock_timestamp() WHERE id="+cid+"; SET CONSTRAINTS ALL IMMEDIATE; ROLLBACK;",/R25_REV_EVENT_REQUIRED/);
 exec("BEGIN; "+claims(7)+"UPDATE schoolnet_private.school_bulletin_v2_cases SET state='approved',approver_id="+q(7)+",row_version=3,updated_at=clock_timestamp() WHERE id="+cid+"; SET CONSTRAINTS ALL IMMEDIATE; ROLLBACK;",/R25_REV_EVENT_REQUIRED/);
 console.log("PASS R25 REVISION SUBMISSION: original-session return, refusal, stale source and reason controls, revalidated council, R2 snapshot, R1 immutable, replay, post-submit lock, legacy approval denied, exact revised approval/replay and refusal; alternate transaction rolled back");
 return approvedProcedure;
}
