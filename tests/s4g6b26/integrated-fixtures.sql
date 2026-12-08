-- Extend ONLY the synthetic enrollment fixture; never replace hosted guards.
INSERT INTO public.profiles VALUES
 ('00000000-0000-4000-8000-000000000030','student'),
 ('00000000-0000-4000-8000-000000000031','student');
CREATE TABLE schoolnet_private.qa_b26_identity(student_id uuid PRIMARY KEY,event_id uuid NOT NULL,reference text NOT NULL,national text);
CREATE TABLE schoolnet_private.qa_b26_council(student_id uuid PRIMARY KEY,event_id uuid NOT NULL,decision jsonb NOT NULL,confirmed boolean NOT NULL DEFAULT false);
REVOKE ALL ON schoolnet_private.qa_b26_identity,schoolnet_private.qa_b26_council FROM PUBLIC,anon,authenticated,service_role;
-- Test-only roster extends the single-student stand-in. Do not deploy this fixture.
CREATE OR REPLACE FUNCTION schoolnet_private.s4g6a_scope(uuid,uuid,uuid,uuid) RETURNS void LANGUAGE plpgsql STABLE AS $f$
BEGIN
 IF $1 IS DISTINCT FROM '00000000-0000-4000-8000-000000000001'::uuid OR $2 IS DISTINCT FROM '00000000-0000-4000-8000-000000000002'::uuid OR $3 IS DISTINCT FROM '00000000-0000-4000-8000-000000000003'::uuid
 OR $4 NOT IN ('00000000-0000-4000-8000-000000000004'::uuid,'00000000-0000-4000-8000-000000000030'::uuid,'00000000-0000-4000-8000-000000000031'::uuid) OR $4 IS NULL
 OR auth.uid() IS NULL OR auth.uid() NOT IN ('00000000-0000-4000-8000-000000000010'::uuid,'00000000-0000-4000-8000-000000000011'::uuid)
 THEN RAISE EXCEPTION 'SCOPE_DENIED' USING ERRCODE='42501';END IF;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.s4g6b24_read(uuid,uuid,uuid,uuid) RETURNS jsonb LANGUAGE plpgsql STABLE AS $f$
DECLARE rec schoolnet_private.qa_b26_identity%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.s4g6a_scope($1,$2,$3,$4);
 SELECT * INTO rec FROM schoolnet_private.qa_b26_identity WHERE student_id=$4;
 RETURN jsonb_build_object('schoolYearId',schoolnet_private.s4g4_read_scope($1,$2,$3),'identity',jsonb_build_object('canEdit',schoolnet_private.s4g4b_has_grant($1,auth.uid(),'decide'),'recordId',rec.event_id,'sourceReference',rec.reference,'nationalMatricule',rec.national));
END $f$;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_identity_attendance(uuid,uuid,uuid,uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b24_read($1,$2,$3,$4)
$f$;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_identity_save(uuid,uuid,uuid,uuid,uuid,jsonb,text,text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE rec schoolnet_private.qa_b26_identity%ROWTYPE;eid uuid:=gen_random_uuid();
BEGIN
 PERFORM schoolnet_private.s4g6a_scope($1,$2,$3,$4);
 IF NOT schoolnet_private.s4g4b_has_grant($1,auth.uid(),'decide') THEN RAISE EXCEPTION 'DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO rec FROM schoolnet_private.qa_b26_identity WHERE student_id=$4;
 IF rec.event_id IS DISTINCT FROM $5 THEN RAISE EXCEPTION 'STALE' USING ERRCODE='PT409';END IF;
 IF $6->>'sourceReference' IS NULL OR $6->>'sourceReference'='AUTO' OR length($6->>'sourceReference')>120 THEN RAISE EXCEPTION 'REFERENCE';END IF;
 INSERT INTO schoolnet_private.qa_b26_identity VALUES($4,eid,$6->>'sourceReference',$6->>'nationalMatricule') ON CONFLICT(student_id) DO UPDATE SET event_id=excluded.event_id,reference=excluded.reference,national=excluded.national;
 RETURN jsonb_build_object('eventId',eid,'identity',$6);
END $f$;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_council(uuid,uuid,uuid,uuid) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM schoolnet_private.s4g6a_scope($1,$2,$3,$4);
 RETURN jsonb_build_object('canPropose',schoolnet_private.s4g4b_has_grant($1,auth.uid(),'submit'));
END $f$;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_council_action(uuid,uuid,uuid,uuid,text,uuid,text,jsonb,text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $f$
DECLARE rec schoolnet_private.qa_b26_council%ROWTYPE;eid uuid:=gen_random_uuid();
BEGIN
 PERFORM schoolnet_private.s4g6a_scope($1,$2,$3,$4);
 SELECT * INTO rec FROM schoolnet_private.qa_b26_council WHERE student_id=$4;
 IF rec.event_id IS DISTINCT FROM $6 OR $7 IS DISTINCT FROM 'qa-digest' THEN RAISE EXCEPTION 'STALE' USING ERRCODE='PT409';END IF;
 IF $5='proposed' AND schoolnet_private.s4g4b_has_grant($1,auth.uid(),'submit') AND $8->>'reference' IS NOT NULL AND $8->>'reference'<>'AUTO' AND length($8->>'reference')<=120 THEN
  INSERT INTO schoolnet_private.qa_b26_council VALUES($4,eid,$8,false) ON CONFLICT(student_id) DO UPDATE SET event_id=excluded.event_id,decision=excluded.decision,confirmed=false;
  RETURN jsonb_build_object('eventId',eid,'decision',$8);
 ELSIF $5='confirmed' AND schoolnet_private.s4g4b_has_grant($1,auth.uid(),'decide') AND rec.event_id IS NOT NULL AND $8 IS NULL THEN
  UPDATE schoolnet_private.qa_b26_council SET confirmed=true,event_id=eid WHERE student_id=$4;
  RETURN jsonb_build_object('eventId',eid,'decision',rec.decision);
 END IF;
 RAISE EXCEPTION 'DENIED' USING ERRCODE='42501';
END $f$;
-- Synthetic historical evidence: no candidate may alter it.
CREATE TABLE schoolnet_private.qa_b26_history(id integer PRIMARY KEY,revision integer,sha text);
INSERT INTO schoolnet_private.qa_b26_history VALUES(1,1,repeat('a',64)),(2,2,repeat('b',64));
