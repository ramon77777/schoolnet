-- S4-G.6-B hosted test pilot ONLY. Additive: no publication table/state/grant.
BEGIN;
SET LOCAL lock_timeout='4s';
SET LOCAL statement_timeout='60s';
DO $guard$
BEGIN
 IF to_regclass('schoolnet_private.school_bulletin_v2_pdf_artifacts') IS NOT NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_pilot_visas') IS NOT NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL
 OR to_regprocedure('schoolnet_private.s4g6a_scope(uuid,uuid,uuid,uuid)') IS NULL
 OR EXISTS(SELECT 1 FROM storage.buckets WHERE id='schoolnet-v2-pilot-private-pdf')
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases WHERE school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e' AND state='approved')<>1
 THEN RAISE EXCEPTION 'S4G6B_PREFLIGHT'; END IF;
END $guard$;
CREATE TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id uuid NOT NULL REFERENCES public.schoolnet_schools(id),
 case_id uuid NOT NULL,
 snapshot_id uuid NOT NULL,
 document_revision integer NOT NULL CHECK(document_revision BETWEEN 1 AND 50),
 bucket_id text NOT NULL DEFAULT 'schoolnet-v2-pilot-private-pdf'
  CHECK(bucket_id='schoolnet-v2-pilot-private-pdf'),
 object_path text NOT NULL CHECK(length(object_path) BETWEEN 50 AND 400)
  CHECK(object_path NOT LIKE '%..%'),
 pdf_sha256 text NOT NULL CHECK(pdf_sha256 ~ '^[0-9a-f]{64}$'),
 source_digest text NOT NULL CHECK(source_digest ~ '^[0-9a-f]{64}$'),
 bytes integer NOT NULL CHECK(bytes BETWEEN 500 AND 1048576),
 object_fingerprint text NOT NULL CHECK(object_fingerprint ~ '^[0-9a-f]{64}$'),
 prepared_by uuid NOT NULL REFERENCES public.profiles(id) CHECK(prepared_by='616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid),
 prepared_case_version integer NOT NULL CHECK(prepared_case_version>0),
 CHECK(school_id='815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid),
 status text NOT NULL DEFAULT 'prepared' CHECK(status='prepared'),
 prepared_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(school_id,case_id)
  REFERENCES schoolnet_private.school_bulletin_v2_cases(school_id,id),
 FOREIGN KEY(school_id,snapshot_id)
  REFERENCES schoolnet_private.school_bulletin_v2_snapshots(school_id,id),
 UNIQUE(school_id,case_id,document_revision),
 UNIQUE(bucket_id,object_path),
 UNIQUE(school_id,snapshot_id)
);

ALTER TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts
 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_pdf_artifacts
 FROM PUBLIC,anon,authenticated,service_role;

CREATE TRIGGER s4d6_pdf_manifest_no_mutation
 BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_pdf_artifacts
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();

-- A visa of the specimen is an immutable administrative record, NOT a
-- publication authorization. Same existing pilot admin, separate explicit act.
CREATE TABLE schoolnet_private.school_bulletin_v2_pilot_visas (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 artifact_id uuid NOT NULL UNIQUE REFERENCES schoolnet_private.school_bulletin_v2_pdf_artifacts(id),
 actor_id uuid NOT NULL REFERENCES public.profiles(id) CHECK(actor_id='616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid),
 case_version integer NOT NULL CHECK(case_version>0),
 pdf_sha256 text NOT NULL CHECK(pdf_sha256 ~ '^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE schoolnet_private.school_bulletin_v2_pilot_visas ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE schoolnet_private.school_bulletin_v2_pilot_visas FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER s4g6b_visa_no_mutation BEFORE UPDATE OR DELETE ON schoolnet_private.school_bulletin_v2_pilot_visas
 FOR EACH ROW EXECUTE FUNCTION schoolnet_private.s4d3k_immutable();
CREATE FUNCTION schoolnet_private.s4g6b_approved_source(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; live jsonb;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR c.state<>'approved' OR auth.uid() IS DISTINCT FROM '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid OR auth.uid() IS DISTINCT FROM c.approver_id
 OR c.requester_id IS NULL OR c.requester_id=c.approver_id OR public.get_my_role()::text IS DISTINCT FROM 'school_admin'
 THEN RAISE EXCEPTION 'S4G6B_APPROVAL_REQUIRED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF NOT EXISTS(SELECT 1 FROM public.profiles pr
 JOIN public.schoolnet_school_memberships m ON m.user_id=pr.id AND m.school_id=c.school_id
 WHERE pr.id=c.approver_id AND pr.role::text='school_admin' AND m.member_role='school_admin'
 AND m.status='active' AND m.revoked_at IS NULL)
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.approver_id,'decide')
 OR NOT schoolnet_private.s4g4b_has_grant(c.school_id,c.requester_id,'submit')
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e
 WHERE e.case_id=c.id AND e.school_id=c.school_id AND e.actor_id=c.approver_id AND e.action='approval_granted' AND e.to_version=c.row_version)
 THEN RAISE EXCEPTION 'S4G6B_APPROVAL_REVOKED' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.s4g4b_current_snapshot(c);
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
 WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=c.requester_id
 AND d.school_id=c.school_id AND d.class_id=c.class_id AND d.school_year_id=c.school_year_id
 AND schoolnet_private.s4g1_principal_effective(d.id))
 THEN RAISE EXCEPTION 'S4G6B_MANDATE_REVOKED' USING ERRCODE='42501';END IF;
 live:=schoolnet_private.s4g4b_live_source(c.school_id,c.period_id,c.class_id,c.student_id);
 IF encode(sha256(convert_to(live::text,'UTF8')),'hex') IS DISTINCT FROM s.source_digest
 THEN RAISE EXCEPTION 'S4G6B_OBSOLETE_SOURCE' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,
 'periodId',c.period_id,'studentId',c.student_id,'snapshotId',s.id,'documentRevision',c.document_revision,
 'sourceDigest',s.source_digest,'projection',s.source_projection,'caseState',c.state);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b_approved_source(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.s4g6b_object_fingerprint(p_path text,p_bytes integer)
RETURNS text LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
 SELECT encode(sha256(convert_to(jsonb_build_object('id',o.id,'version',o.version,'updated',o.updated_at,'metadata',o.metadata)::text,'UTF8')),'hex')
 FROM storage.objects o JOIN storage.buckets b ON b.id=o.bucket_id
 WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=p_path AND NOT b.public AND o.archived_at IS NULL
 AND COALESCE(o.is_delete_marker,false)=false AND o.metadata->>'size'=p_bytes::text
 AND o.metadata->>'mimetype'='application/pdf';
$f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b_object_fingerprint(text,integer) FROM PUBLIC,anon,authenticated,service_role;

-- Browser read model: no Storage paths, raw digest of notes or credentials.
CREATE FUNCTION schoolnet_private.s4g6b_controls(p_case uuid,p_version integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE;
 v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; ready boolean:=false; valid_object boolean:=false;
BEGIN
 IF auth.uid() IS DISTINCT FROM '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid THEN RAISE EXCEPTION 'S4G6B_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR c.row_version IS DISTINCT FROM p_version THEN RAISE EXCEPTION 'S4G6B_VERSION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.s4g6a_scope(c.school_id,c.period_id,c.class_id,c.student_id);
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF c.state='approved' AND c.approver_id=auth.uid() THEN
  BEGIN PERFORM schoolnet_private.s4g6b_approved_source(c.id);ready:=true;
  EXCEPTION WHEN insufficient_privilege OR invalid_parameter_value THEN ready:=false;END;
 END IF;
 SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x
 WHERE x.school_id=c.school_id AND x.case_id=c.id AND x.snapshot_id=c.snapshot_id AND x.document_revision=c.document_revision
 AND x.prepared_case_version=c.row_version;
 IF FOUND THEN
  valid_object:=schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS NOT DISTINCT FROM a.object_fingerprint;
  SELECT * INTO v FROM schoolnet_private.school_bulletin_v2_pilot_visas x WHERE x.artifact_id=a.id AND x.case_version=c.row_version AND x.pdf_sha256=a.pdf_sha256;
 END IF;
 RETURN jsonb_build_object('caseId',c.id,'version',c.row_version,'documentRevision',c.document_revision,'state',c.state,
 'sourceReady',ready,'canPrepare',ready AND a.id IS NULL,'canPreview',ready AND valid_object,
 'canVisa',ready AND valid_object AND v.id IS NULL,'visaAt',CASE WHEN ready AND valid_object THEN v.created_at ELSE NULL END,
 'pdf',CASE WHEN a.id IS NOT NULL THEN jsonb_build_object('sha256',a.pdf_sha256,'bytes',a.bytes,'preparedAt',a.prepared_at,'objectValid',valid_object) ELSE NULL END);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.s4g6b_controls(uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_private.s4g6b_controls(uuid,integer) TO authenticated;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_pdf_controls(p_case_id uuid,p_expected_version integer)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_private.s4g6b_controls(p_case_id,p_expected_version);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_pdf_controls(uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_pdf_controls(uuid,integer) TO authenticated;

-- Service-only bridge. Edge verifies JWT with GoTrue before deriving actor/session.
-- No client-supplied actor/path, no authenticated EXECUTE on the bridge.
-- Function-local GUC restores the original claim on exit.
CREATE SCHEMA schoolnet_pdf_worker_private;
REVOKE ALL ON SCHEMA schoolnet_pdf_worker_private FROM PUBLIC,anon,authenticated,service_role;
GRANT USAGE ON SCHEMA schoolnet_pdf_worker_private TO service_role;
CREATE FUNCTION schoolnet_pdf_worker_private.s4g6b_worker(p_actor uuid,p_session uuid,p_exp bigint,p_case uuid,p_version integer,p_action text,p_sha text,p_bytes integer,p_fp text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE;
 v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; src jsonb; path text; fp text; digest text; before_sub text:=current_setting('request.jwt.claim.sub',true); result jsonb;
BEGIN
 IF p_actor IS DISTINCT FROM '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid OR p_session IS NULL OR p_exp IS NULL
 OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours')
 OR p_case IS NULL OR p_version IS NULL OR p_version NOT BETWEEN 1 AND 200
 OR p_action IS NULL OR p_action NOT IN ('source','inspect','register','preview','visa')
 OR NOT EXISTS(SELECT 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id
 WHERE s.id=p_session AND s.user_id=p_actor AND (s.not_after IS NULL OR s.not_after>clock_timestamp())
 AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL)
 THEN RAISE EXCEPTION 'S4G6B_SESSION_DENIED' USING ERRCODE='42501';END IF;
 PERFORM set_config('request.jwt.claim.sub',p_actor::text,true);
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR c.row_version IS DISTINCT FROM p_version THEN RAISE EXCEPTION 'S4G6B_VERSION' USING ERRCODE='PT409';END IF;
 IF p_action IN ('register','visa') THEN
  PERFORM 1 FROM public.classes WHERE id=c.class_id FOR UPDATE;
  SELECT * INTO STRICT c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR UPDATE;
  IF c.row_version IS DISTINCT FROM p_version THEN RAISE EXCEPTION 'S4G6B_VERSION' USING ERRCODE='PT409';END IF;
  -- Bound the live session through commit. No whole-school locks for preparation.
  PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=p_session AND s.user_id=p_actor
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
  IF NOT FOUND OR p_exp<=extract(epoch FROM clock_timestamp()) THEN RAISE EXCEPTION 'S4G6B_SESSION_DENIED' USING ERRCODE='42501';END IF;
 END IF;
 src:=schoolnet_private.s4g6b_approved_source(c.id);
 digest:=src->>'sourceDigest';
 SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x
 WHERE x.school_id=c.school_id AND x.case_id=c.id AND x.document_revision=c.document_revision;
 IF a.id IS NOT NULL AND (a.snapshot_id IS DISTINCT FROM c.snapshot_id OR a.source_digest IS DISTINCT FROM digest
 OR a.prepared_case_version IS DISTINCT FROM c.row_version) THEN RAISE EXCEPTION 'S4G6B_MANIFEST_MISMATCH' USING ERRCODE='42501';END IF;
 IF p_action='source' THEN
  IF a.id IS NOT NULL THEN result:=jsonb_build_object('exists',true); PERFORM set_config('request.jwt.claim.sub',COALESCE(before_sub,''),true); RETURN result;END IF;
  result:=jsonb_build_object('exists',false,'source',src); PERFORM set_config('request.jwt.claim.sub',COALESCE(before_sub,''),true); RETURN result;
 END IF;
 IF p_action='preview' OR p_action='visa' THEN
  IF a.id IS NULL OR p_sha IS DISTINCT FROM a.pdf_sha256 OR p_bytes IS DISTINCT FROM a.bytes THEN RAISE EXCEPTION 'S4G6B_PDF_REQUIRED' USING ERRCODE='42501';END IF;
 END IF;
 IF p_sha IS NULL OR p_sha !~ '^[0-9a-f]{64}$' OR p_bytes IS NULL OR p_bytes NOT BETWEEN 500 AND 1048576
 THEN RAISE EXCEPTION 'S4G6B_PDF_INVALID' USING ERRCODE='22023';END IF;
 path:=concat_ws('/',c.school_id,c.school_year_id,c.class_id,c.period_id,c.id,'revision-'||c.document_revision||'-'||digest||'-'||p_sha||'.pdf');
 fp:=schoolnet_private.s4g6b_object_fingerprint(path,p_bytes);
 IF fp IS NULL THEN RAISE EXCEPTION 'S4G6B_PRIVATE_OBJECT_REQUIRED' USING ERRCODE='42501';END IF;
 IF a.id IS NOT NULL AND (a.object_path IS DISTINCT FROM path OR a.pdf_sha256 IS DISTINCT FROM p_sha
 OR a.bytes IS DISTINCT FROM p_bytes OR a.object_fingerprint IS DISTINCT FROM fp)
 THEN RAISE EXCEPTION 'S4G6B_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
 IF p_action IN ('inspect','preview') THEN
  result:=jsonb_build_object('path',path,'fingerprint',fp,'sha256',p_sha,'bytes',p_bytes); PERFORM set_config('request.jwt.claim.sub',COALESCE(before_sub,''),true); RETURN result;
 END IF;
 IF p_fp IS DISTINCT FROM fp THEN RAISE EXCEPTION 'S4G6B_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
 IF p_action='register' THEN
  IF a.id IS NULL THEN
   INSERT INTO schoolnet_private.school_bulletin_v2_pdf_artifacts(school_id,case_id,snapshot_id,document_revision,bucket_id,object_path,pdf_sha256,source_digest,bytes,object_fingerprint,prepared_by,prepared_case_version)
   VALUES(c.school_id,c.id,c.snapshot_id,c.document_revision,'schoolnet-v2-pilot-private-pdf',path,p_sha,digest,p_bytes,fp,p_actor,c.row_version) RETURNING * INTO a;
  END IF;
  result:=jsonb_build_object('caseId',c.id,'version',c.row_version,'pdfPrepared',true); PERFORM set_config('request.jwt.claim.sub',COALESCE(before_sub,''),true); RETURN result;
 END IF;
 -- A separate visa ledger bound to this exact approved revision and PDF.
 INSERT INTO schoolnet_private.school_bulletin_v2_pilot_visas(artifact_id,actor_id,case_version,pdf_sha256)
 VALUES(a.id,p_actor,c.row_version,p_sha) ON CONFLICT(artifact_id) DO NOTHING;
 SELECT * INTO STRICT v FROM schoolnet_private.school_bulletin_v2_pilot_visas WHERE artifact_id=a.id;
 IF v.case_version<>c.row_version OR v.pdf_sha256<>p_sha OR v.actor_id<>p_actor THEN RAISE EXCEPTION 'S4G6B_VISA_MISMATCH' USING ERRCODE='42501';END IF;
 result:=jsonb_build_object('caseId',c.id,'version',c.row_version,'visaAt',v.created_at); PERFORM set_config('request.jwt.claim.sub',COALESCE(before_sub,''),true); RETURN result;
EXCEPTION WHEN OTHERS THEN
 PERFORM set_config('request.jwt.claim.sub',COALESCE(before_sub,''),true);
 RAISE;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_pdf_worker_private.s4g6b_worker(uuid,uuid,bigint,uuid,integer,text,text,integer,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION schoolnet_pdf_worker_private.s4g6b_worker(uuid,uuid,bigint,uuid,integer,text,text,integer,text) TO service_role;
CREATE FUNCTION public.schoolnet_bulletin_v2_pilot_pdf_worker(p_actor uuid,p_session uuid,p_exp bigint,p_case_id uuid,p_expected_version integer,p_action text,p_pdf_sha256 text,p_bytes integer,p_fingerprint text)
RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $f$
 SELECT schoolnet_pdf_worker_private.s4g6b_worker(p_actor,p_session,p_exp,p_case_id,p_expected_version,p_action,p_pdf_sha256,p_bytes,p_fingerprint);
$f$;
REVOKE ALL ON FUNCTION public.schoolnet_bulletin_v2_pilot_pdf_worker(uuid,uuid,bigint,uuid,integer,text,text,integer,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.schoolnet_bulletin_v2_pilot_pdf_worker(uuid,uuid,bigint,uuid,integer,text,text,integer,text) TO service_role;
NOTIFY pgrst,'reload schema';
COMMIT;
