-- R2.5-F.2-C.2-C.1 CANDIDATE ONLY: revision-aware PDF reservation identity.
-- Install after E2A, C2A approval and C2B UI. No R2 worker/publication enablement.
-- Existing R1 reservations keep their identifiers, digests and bytes.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
ALTER TABLE schoolnet_private.school_bulletin_r25_pdf_reservations
 ADD COLUMN document_revision integer NOT NULL DEFAULT 1
 CHECK(document_revision BETWEEN 1 AND 50);
-- Do not silently reinterpret an existing reservation from another revision.
DO $verify$
BEGIN
 IF EXISTS(
  SELECT 1 FROM schoolnet_private.school_bulletin_r25_pdf_reservations r
  LEFT JOIN schoolnet_private.school_bulletin_v2_snapshots x ON x.id=r.snapshot_id
  WHERE x.id IS NULL OR x.document_revision IS DISTINCT FROM 1
  OR x.school_id IS DISTINCT FROM r.school_id OR x.r25_scope_id IS DISTINCT FROM r.scope_id
  OR x.source_digest IS DISTINCT FROM r.source_digest
 ) THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_MIGRATION_MISMATCH' USING ERRCODE='42501';END IF;
END $verify$;
ALTER TABLE schoolnet_private.school_bulletin_r25_pdf_reservations
 DROP CONSTRAINT school_bulletin_r25_pdf_reservations_pkey,
 ADD PRIMARY KEY(case_id,document_revision),
 ALTER COLUMN document_revision DROP DEFAULT;
-- New reservations must bind to the exact currently approved snapshot and
-- original named approver. Existing immutable/ACL/RLS guards remain in place.
CREATE FUNCTION schoolnet_private.r25_pdf_reservation_revision_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; x schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND school_id=NEW.school_id AND r25_scope_id=NEW.scope_id FOR SHARE;
 IF NOT FOUND OR c.state IS DISTINCT FROM 'approved'
 OR c.document_revision IS DISTINCT FROM NEW.document_revision
 OR c.snapshot_id IS DISTINCT FROM NEW.snapshot_id OR c.row_version IS DISTINCT FROM NEW.case_version
 OR c.approver_id IS DISTINCT FROM NEW.actor_id OR auth.uid() IS DISTINCT FROM NEW.actor_id
 THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 SELECT * INTO x FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=NEW.snapshot_id AND school_id=NEW.school_id AND r25_scope_id=NEW.scope_id FOR SHARE;
 IF NOT FOUND OR x.document_revision IS DISTINCT FROM NEW.document_revision
 OR x.school_year_id IS DISTINCT FROM c.school_year_id OR x.class_id IS DISTINCT FROM c.class_id OR x.period_id IS DISTINCT FROM c.period_id OR x.student_id IS DISTINCT FROM c.student_id
 OR x.source_digest IS DISTINCT FROM NEW.source_digest OR x.source_digest IS DISTINCT FROM encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex')
 THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_scope_for_case(c.id,(SELECT configuration_id FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id));
 IF s.id IS DISTINCT FROM NEW.scope_id THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pdf_reservation_revision_guard() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_pdf_reservation_revision_guard BEFORE INSERT ON schoolnet_private.school_bulletin_r25_pdf_reservations FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_pdf_reservation_revision_guard();

CREATE OR REPLACE FUNCTION schoolnet_private.r25_api_pdf_worker(p_school uuid,p_case uuid,p_version integer,p_action text,p_actor uuid,p_session uuid,p_exp bigint,p_sha text,p_bytes integer,p_fingerprint text,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE original text:=current_setting('request.jwt.claims',true);
 c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; ss schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
 a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; reservation schoolnet_private.school_bulletin_r25_pdf_reservations%ROWTYPE;
 src jsonb; expected jsonb; result jsonb; digest text; path text; fp text; photo bytea; photo_id uuid;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' OR auth.jwt()->>'role' IS DISTINCT FROM 'service_role' OR current_setting('role',true) IS DISTINCT FROM 'service_role'
 OR p_school IS NULL OR p_case IS NULL OR p_version IS NULL OR p_version<1 OR p_actor IS NULL OR p_session IS NULL OR p_exp IS NULL OR p_exp<=extract(epoch FROM clock_timestamp()) OR p_exp>extract(epoch FROM clock_timestamp()+interval '24 hours') THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
 IF p_action IS NULL OR p_action NOT IN ('source','reserve','inspect','register','visa')
 OR (p_action='source' AND (p_sha IS NOT NULL OR p_bytes IS NOT NULL OR p_fingerprint IS NOT NULL OR p_content IS NOT NULL))
 OR (p_action<>'source' AND (p_sha IS NULL OR p_sha!~'^[a-f0-9]{64}$' OR p_bytes IS NULL OR p_bytes NOT BETWEEN 500 AND 1048576))
 OR (p_action IN ('reserve','inspect') AND (p_fingerprint IS NOT NULL OR p_content IS NOT NULL))
 OR (p_action IN ('register','visa') AND (p_fingerprint IS NULL OR p_fingerprint!~'^[a-f0-9]{64}$' OR p_content IS NULL OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,p_bytes,p_sha)))
 THEN RAISE EXCEPTION 'R25_PDF_WORKER_INVALID' USING ERRCODE='22023';END IF;
 BEGIN
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',p_actor,'role','authenticated','session_id',p_session,'exp',p_exp)::text,true);
  IF auth.uid() IS DISTINCT FROM p_actor THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
  PERFORM schoolnet_private.s4g6b25_session(true);
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=p_case AND x.school_id=p_school AND x.r25_scope_id IS NOT NULL AND x.approver_id=auth.uid();
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_WORKER_DENIED' USING ERRCODE='42501';END IF;
  s:=schoolnet_private.r25_ped_writer_scope(c.school_id,c.period_id,c.class_id,c.student_id,'approver',false);
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases x WHERE x.id=p_case AND x.school_id=p_school AND x.r25_scope_id=s.id FOR UPDATE;
  IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM p_version OR c.document_revision<>1 OR c.approver_id IS DISTINCT FROM p_actor THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_scope_for_case(c.id,s.configuration_id);
  IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_bindings b WHERE b.case_id=c.id AND b.school_id=c.school_id AND (EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_final_events f WHERE f.binding_id=b.id) OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_publication_pending_events p WHERE p.binding_id=b.id AND p.action='abandon'))) THEN RAISE EXCEPTION 'R25_PDF_TERMINAL' USING ERRCODE='PT409';END IF;
  src:=schoolnet_private.r25_verify_approved_source(c.id);
  SELECT * INTO STRICT ss FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=c.snapshot_id AND x.r25_scope_id=s.id AND x.school_id=c.school_id AND x.document_revision=c.document_revision;
  digest:=ss.source_digest;
  IF digest IS DISTINCT FROM src->>'sourceDigest' OR digest IS DISTINCT FROM encode(sha256(convert_to(ss.source_projection::text,'UTF8')),'hex') OR src->'projection' IS DISTINCT FROM ss.source_projection OR octet_length(convert_to(ss.source_projection::text,'UTF8'))>2097152 THEN RAISE EXCEPTION 'R25_PDF_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
  SELECT * INTO reservation FROM schoolnet_private.school_bulletin_r25_pdf_reservations x WHERE x.case_id=c.id AND x.document_revision=c.document_revision;
  IF FOUND AND (reservation.school_id,reservation.scope_id,reservation.snapshot_id,reservation.case_version,reservation.actor_id,reservation.source_digest) IS DISTINCT FROM (c.school_id,s.id,c.snapshot_id,c.row_version,p_actor,digest) THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_CHANGED' USING ERRCODE='PT409';END IF;
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts x WHERE x.case_id=c.id AND x.school_id=c.school_id AND x.document_revision=c.document_revision;
  IF FOUND THEN
   IF reservation.case_id IS NULL OR (a.r25_scope_id,a.snapshot_id,a.prepared_case_version,a.prepared_by,a.source_digest,a.pdf_sha256,a.bytes,a.object_path) IS DISTINCT FROM (s.id,c.snapshot_id,c.row_version,p_actor,digest,reservation.pdf_sha256,reservation.bytes,schoolnet_private.r25_pdf_path(c,digest,reservation.pdf_sha256)) THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_MISMATCH' USING ERRCODE='PT409';END IF;
   SELECT * INTO v FROM schoolnet_private.school_bulletin_v2_pilot_visas x WHERE x.artifact_id=a.id;
   IF FOUND AND (v.r25_scope_id,v.actor_id,v.case_version,v.pdf_sha256) IS DISTINCT FROM (s.id,p_actor,c.row_version,a.pdf_sha256) THEN RAISE EXCEPTION 'R25_PDF_VISA_MISMATCH' USING ERRCODE='PT409';END IF;
  END IF;
  IF p_action='source' THEN
   IF src->'projection'->'professional'->'identity'->>'photoState'='recorded' THEN
    photo_id:=(src->'projection'->'professional'->'identity'->>'recordId')::uuid;
    SELECT x.photo_bytes INTO photo FROM schoolnet_private.school_student_identity_events x WHERE x.id=photo_id AND x.r25_scope_id=s.id AND x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id AND x.student_id=c.student_id;
    IF NOT FOUND OR photo IS NULL OR octet_length(photo) NOT BETWEEN 64 AND 131072 OR encode(sha256(photo),'hex') IS DISTINCT FROM src->'projection'->'professional'->'identity'->>'photoSha256' THEN RAISE EXCEPTION 'R25_PDF_PHOTO_CHANGED' USING ERRCODE='PT409';END IF;
    src:=src||jsonb_build_object('photoBase64',replace(encode(photo,'base64'),chr(10),''));
   END IF;
   expected:=jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,'periodId',c.period_id,'studentId',c.student_id,'snapshotId',ss.id,'sourceDigest',digest,'documentRevision',c.document_revision);
   result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'source',src,'expected',expected,'sourceText',ss.source_projection::text,'reservationSha256',reservation.pdf_sha256,'reservationBytes',reservation.bytes,'artifactId',a.id,'visaId',v.id,'specimenOnly',true);
  ELSE
   path:=schoolnet_private.r25_pdf_path(c,digest,p_sha);
   IF reservation.case_id IS NULL AND p_action='reserve' THEN
    INSERT INTO schoolnet_private.school_bulletin_r25_pdf_reservations(case_id,document_revision,school_id,scope_id,snapshot_id,case_version,actor_id,source_digest,pdf_sha256,bytes) VALUES(c.id,c.document_revision,c.school_id,s.id,ss.id,c.row_version,p_actor,digest,p_sha,p_bytes) RETURNING * INTO reservation;
   END IF;
   IF reservation.case_id IS NULL OR reservation.pdf_sha256 IS DISTINCT FROM p_sha OR reservation.bytes IS DISTINCT FROM p_bytes THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_CHANGED' USING ERRCODE='PT409';END IF;
   IF p_action='reserve' THEN
    result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'sha256',p_sha,'bytes',p_bytes,'path',path,'reserved',true);
   ELSE
    PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=path FOR SHARE OF o,k;
    IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_PRIVATE_OBJECT' USING ERRCODE='42501';END IF;
    fp:=schoolnet_private.s4g6b_object_fingerprint(path,p_bytes);
    IF fp IS NULL OR (a.id IS NOT NULL AND a.object_fingerprint IS DISTINCT FROM fp) THEN RAISE EXCEPTION 'R25_PDF_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
    IF p_action='inspect' THEN
     result:=jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'sha256',p_sha,'bytes',p_bytes,'path',path,'fingerprint',fp,'artifactId',a.id,'visaId',v.id);
    ELSE
     IF fp IS DISTINCT FROM p_fingerprint THEN RAISE EXCEPTION 'R25_PDF_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
     result:=schoolnet_private.r25_pdf_write(c.id,c.row_version,p_action,p_sha,fp,p_content);
     result:=result||jsonb_build_object('caseId',c.id,'caseVersion',c.row_version,'specimenOnly',true);
    END IF;
   END IF;
  END IF;
  PERFORM schoolnet_private.r25_ped_writer_finish(s);
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
 EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('request.jwt.claims',coalesce(original,''),true);
  RAISE;
 END;
 RETURN result;
END $f$;
-- CREATE OR REPLACE keeps the existing closed ACL. Assert it explicitly.
REVOKE ALL ON FUNCTION schoolnet_private.r25_api_pdf_worker(uuid,uuid,integer,text,uuid,uuid,bigint,text,integer,text,bytea) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
