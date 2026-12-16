-- R2.5-F.2-C.2-C.2-A CANDIDATE ONLY. Revised preparation/visa, no publication.
-- Apply after E2A, F2C2A fence and F2C2C1 reservations. No hosted grants.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='30s';
CREATE FUNCTION schoolnet_private.r25_pdf_scope_for_case(p_case uuid,p_config uuid)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE;
BEGIN
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions,schoolnet_private.school_bulletin_r25_scope_closures IN SHARE MODE NOWAIT;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR SHARE;
 IF NOT FOUND OR c.r25_scope_id IS NULL OR c.state IS DISTINCT FROM 'approved' THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 IF c.document_revision NOT BETWEEN 1 AND 50 OR c.row_version<>3*c.document_revision THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id AND school_id=c.school_id AND school_year_id=c.school_year_id AND class_id=c.class_id AND period_id=c.period_id AND student_id=c.student_id AND teacher_id=c.requester_id AND approver_id=c.approver_id AND configuration_id=p_config;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp()
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=c.snapshot_id AND x.r25_scope_id=s.id AND x.document_revision=c.document_revision)
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e WHERE e.case_id=c.id AND e.r25_scope_id=s.id AND e.actor_id=s.approver_id AND e.action='approval_granted' AND e.from_version=c.row_version-1 AND e.to_version=c.row_version)
 THEN RAISE EXCEPTION 'R25_PUBLICATION_SCOPE' USING ERRCODE='42501';END IF;
 RETURN s;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_pdf_scope_for_case(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_pdf_reservation_revision_guard()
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
 s:=schoolnet_private.r25_pdf_scope_for_case(c.id,(SELECT configuration_id FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id));
 IF s.id IS DISTINCT FROM NEW.scope_id THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN NEW;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_pdf_physical_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF TG_TABLE_NAME='school_bulletin_v2_pdf_artifacts' THEN
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND school_id=NEW.school_id FOR SHARE;
  IF NOT FOUND OR c.r25_scope_id IS DISTINCT FROM NEW.r25_scope_id THEN RAISE EXCEPTION 'R25_PDF_MARKER' USING ERRCODE='42501';END IF;
  IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE id=NEW.id; -- no pre-existing manifest replacement
  IF FOUND THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_EXISTS' USING ERRCODE='PT409';END IF;
  SELECT * INTO snap FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=c.snapshot_id AND r25_scope_id=c.r25_scope_id;
  IF NOT FOUND OR NEW.snapshot_id IS DISTINCT FROM c.snapshot_id OR NEW.document_revision IS DISTINCT FROM c.document_revision OR NEW.source_digest IS DISTINCT FROM snap.source_digest OR NEW.prepared_case_version IS DISTINCT FROM c.row_version OR NEW.prepared_by IS DISTINCT FROM c.approver_id OR NEW.object_path IS DISTINCT FROM schoolnet_private.r25_pdf_path(c,NEW.source_digest,NEW.pdf_sha256)
  OR schoolnet_private.s4g6b_object_fingerprint(NEW.object_path,NEW.bytes) IS DISTINCT FROM NEW.object_fingerprint THEN RAISE EXCEPTION 'R25_PDF_PHYSICAL' USING ERRCODE='42501';END IF;
 ELSE
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE id=NEW.artifact_id FOR SHARE;
  IF NOT FOUND OR a.r25_scope_id IS DISTINCT FROM NEW.r25_scope_id THEN RAISE EXCEPTION 'R25_PDF_MARKER' USING ERRCODE='42501';END IF;
  IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=a.case_id AND r25_scope_id=a.r25_scope_id FOR SHARE;
  IF NOT FOUND OR a.document_revision IS DISTINCT FROM c.document_revision OR NEW.actor_id IS DISTINCT FROM c.approver_id OR NEW.case_version IS DISTINCT FROM c.row_version OR NEW.pdf_sha256 IS DISTINCT FROM a.pdf_sha256 OR a.snapshot_id IS DISTINCT FROM c.snapshot_id OR a.prepared_case_version IS DISTINCT FROM c.row_version OR schoolnet_private.s4g6b_object_fingerprint(a.object_path,a.bytes) IS DISTINCT FROM a.object_fingerprint THEN RAISE EXCEPTION 'R25_PDF_PHYSICAL' USING ERRCODE='42501';END IF;
 END IF;
 IF c.document_revision NOT BETWEEN 1 AND 50 OR c.row_version<>3*c.document_revision THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=c.r25_scope_id;
 IF NOT FOUND OR auth.uid() IS DISTINCT FROM s.approver_id OR c.approver_id IS DISTINCT FROM s.approver_id OR c.state IS DISTINCT FROM 'approved' OR NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PDF_ACTOR' USING ERRCODE='42501';END IF;
 -- For R2+, require an exact immutable reservation even on the physical
 -- insert path. R1 owner-only compatibility fixtures are unchanged.
 IF c.document_revision>1 AND NOT EXISTS(
  SELECT 1 FROM schoolnet_private.school_bulletin_r25_pdf_reservations r
  WHERE r.case_id=c.id AND r.document_revision=c.document_revision AND r.scope_id=s.id AND r.school_id=c.school_id AND r.snapshot_id=c.snapshot_id AND r.case_version=c.row_version AND r.actor_id=c.approver_id
  AND r.pdf_sha256=NEW.pdf_sha256
  AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots x WHERE x.id=r.snapshot_id AND x.source_digest=r.source_digest)
  AND CASE WHEN TG_TABLE_NAME='school_bulletin_v2_pdf_artifacts' THEN r.bytes=(to_jsonb(NEW)->>'bytes')::integer ELSE r.bytes=a.bytes END
 ) THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_pdf_scope_for_case(c.id,s.configuration_id);
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN NEW;
END $f$;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_pdf_write(p_case uuid,p_version integer,p_action text,p_sha text,p_fingerprint text,p_content bytea)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; a schoolnet_private.school_bulletin_v2_pdf_artifacts%ROWTYPE; v schoolnet_private.school_bulletin_v2_pilot_visas%ROWTYPE; src jsonb; path text; fp text; n integer; created boolean:=false;
BEGIN
 IF p_action IS NULL OR p_action NOT IN ('register','visa') OR p_version IS NULL OR p_version<1 OR p_fingerprint IS NULL OR p_fingerprint!~'^[0-9a-f]{64}$' OR NOT schoolnet_private.s4g6c_verify_pdf_bytes(p_content,octet_length(p_content),p_sha) THEN RAISE EXCEPTION 'R25_PDF_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id IS NOT NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_ACTOR' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_ped_writer_scope(c.school_id,c.period_id,c.class_id,c.student_id,'approver',false);
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id=s.id FOR UPDATE;
 IF NOT FOUND OR c.row_version IS DISTINCT FROM p_version OR c.state IS DISTINCT FROM 'approved' OR c.approver_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_pdf_scope_for_case(c.id,s.configuration_id);
 src:=schoolnet_private.r25_verify_approved_source(c.id);
 path:=schoolnet_private.r25_pdf_path(c,src->>'sourceDigest',p_sha); n:=octet_length(p_content);
 IF c.document_revision>1 AND NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pdf_reservations r WHERE r.case_id=c.id AND r.document_revision=c.document_revision AND r.school_id=c.school_id AND r.scope_id=s.id AND r.snapshot_id=c.snapshot_id AND r.case_version=c.row_version AND r.actor_id=auth.uid() AND r.source_digest=src->>'sourceDigest' AND r.pdf_sha256=p_sha AND r.bytes=n) THEN RAISE EXCEPTION 'R25_PDF_RESERVATION_REVISION' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM storage.objects o JOIN storage.buckets k ON k.id=o.bucket_id AND NOT k.public WHERE o.bucket_id='schoolnet-v2-pilot-private-pdf' AND o.name=path FOR SHARE OF o,k;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PDF_PRIVATE_OBJECT' USING ERRCODE='42501';END IF;
 fp:=schoolnet_private.s4g6b_object_fingerprint(path,n);
 IF fp IS NULL OR fp IS DISTINCT FROM p_fingerprint THEN RAISE EXCEPTION 'R25_PDF_OBJECT_CHANGED' USING ERRCODE='PT409';END IF;
 SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_pdf_artifacts WHERE case_id=c.id AND school_id=c.school_id AND document_revision=c.document_revision;
 IF FOUND AND (a.r25_scope_id,a.snapshot_id,a.prepared_case_version,a.prepared_by,a.object_path,a.source_digest,a.pdf_sha256,a.bytes,a.object_fingerprint) IS DISTINCT FROM (s.id,c.snapshot_id,c.row_version,auth.uid(),path,src->>'sourceDigest',p_sha,n,fp) THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_MISMATCH' USING ERRCODE='PT409';END IF;
 IF p_action='register' THEN
  IF a.id IS NULL THEN
   INSERT INTO schoolnet_private.school_bulletin_v2_pdf_artifacts(r25_scope_id,school_id,case_id,snapshot_id,document_revision,bucket_id,object_path,pdf_sha256,source_digest,bytes,object_fingerprint,prepared_by,prepared_case_version)
   VALUES(s.id,c.school_id,c.id,c.snapshot_id,c.document_revision,'schoolnet-v2-pilot-private-pdf',path,p_sha,src->>'sourceDigest',n,fp,auth.uid(),c.row_version) RETURNING * INTO a;
   created:=true;
  END IF;
 ELSE
  IF a.id IS NULL THEN RAISE EXCEPTION 'R25_PDF_MANIFEST_REQUIRED' USING ERRCODE='42501';END IF;
  SELECT * INTO v FROM schoolnet_private.school_bulletin_v2_pilot_visas WHERE artifact_id=a.id;
  IF FOUND THEN
   IF (v.r25_scope_id,v.actor_id,v.case_version,v.pdf_sha256) IS DISTINCT FROM (s.id,auth.uid(),c.row_version,p_sha) THEN RAISE EXCEPTION 'R25_PDF_VISA_MISMATCH' USING ERRCODE='PT409';END IF;
  ELSE
   INSERT INTO schoolnet_private.school_bulletin_v2_pilot_visas(r25_scope_id,artifact_id,actor_id,case_version,pdf_sha256) VALUES(s.id,a.id,auth.uid(),c.row_version,p_sha) RETURNING * INTO v;
   created:=true;
  END IF;
 END IF;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('artifactId',a.id,'visaId',v.id,'sha256',a.pdf_sha256,'bytes',a.bytes,'action',p_action,'replayed',NOT created);
END $f$;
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
  IF NOT FOUND OR c.state IS DISTINCT FROM 'approved' OR c.row_version IS DISTINCT FROM p_version OR c.document_revision NOT BETWEEN 1 AND 50 OR c.row_version<>3*c.document_revision OR c.approver_id IS DISTINCT FROM p_actor THEN RAISE EXCEPTION 'R25_PDF_VERSION' USING ERRCODE='PT409';END IF;
  PERFORM schoolnet_private.r25_pdf_scope_for_case(c.id,s.configuration_id);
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
REVOKE ALL ON FUNCTION schoolnet_private.r25_pdf_reservation_revision_guard(),schoolnet_private.r25_pdf_physical_guard(),schoolnet_private.r25_pdf_write(uuid,integer,text,text,text,bytea),schoolnet_private.r25_api_pdf_worker(uuid,uuid,integer,text,uuid,uuid,bigint,text,integer,text,bytea),public.schoolnet_bulletin_r25_pdf_worker(uuid,uuid,integer,text,uuid,uuid,bigint,text,integer,text,bytea) FROM PUBLIC,anon,authenticated,service_role;
-- Do not replace r25_scope_for_case or r25_revision_binding_fence.
COMMIT;
