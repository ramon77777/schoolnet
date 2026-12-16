-- R2.5-C.2-B.2-B CANDIDATE ONLY. Bounded physical specimen and real writers.
-- Requires configuration and pedagogical source candidate. No hosted application.
-- Preserve every original fixed CHECK for NULL-marker legacy rows.
-- Install before any R2.5 scope is created; do not alter legacy row values.
BEGIN;
SET LOCAL lock_timeout='2s';
SET LOCAL statement_timeout='60s';
DO $guard$
DECLARE item record;
BEGIN
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes) THEN RAISE EXCEPTION 'R25_PHYSICAL_REQUIRES_EMPTY_SCOPE_REGISTRY';END IF;
 FOR item IN SELECT * FROM (VALUES
 ('school_bulletin_v2_cases','s4g6a_case_pilot','CHECK (((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid) AND (school_year_id = ''9583e1c8-528e-42f8-ac43-197da5a988d0''::uuid) AND (class_id = ''87c9efab-0a3d-4926-b713-cea0e35c0e32''::uuid) AND (period_id = ''1908827c-7349-442c-9ff8-8ff33835636e''::uuid) AND (student_id = ''3610b265-040c-48b8-8a52-15da7d2185be''::uuid) AND (publication_authorizer_id IS NULL)))'),
 ('school_bulletin_v2_council_events','school_bulletin_v2_council_events_check','CHECK ((((action = ''proposed''::text) AND (actor_id = ''d93e36b4-c161-4855-a825-8978ecd7b744''::uuid)) OR ((action = ANY (ARRAY[''confirmed''::text, ''returned''::text])) AND (actor_id = ''616cd60a-5d06-4451-8e85-9fcc583f2774''::uuid))))'),
 ('school_bulletin_v2_council_events','school_bulletin_v2_council_events_class_id_check','CHECK ((class_id = ''87c9efab-0a3d-4926-b713-cea0e35c0e32''::uuid))'),
 ('school_bulletin_v2_council_events','school_bulletin_v2_council_events_period_id_check','CHECK ((period_id = ''1908827c-7349-442c-9ff8-8ff33835636e''::uuid))'),
 ('school_bulletin_v2_council_events','school_bulletin_v2_council_events_school_id_check','CHECK ((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid))'),
 ('school_bulletin_v2_council_events','school_bulletin_v2_council_events_school_year_id_check','CHECK ((school_year_id = ''9583e1c8-528e-42f8-ac43-197da5a988d0''::uuid))'),
 ('school_bulletin_v2_council_events','school_bulletin_v2_council_events_student_id_check','CHECK ((student_id = ''3610b265-040c-48b8-8a52-15da7d2185be''::uuid))'),
 ('school_bulletin_v2_events','s4g6a_event_pilot','CHECK (((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid) AND (actor_id = ANY (ARRAY[''d93e36b4-c161-4855-a825-8978ecd7b744''::uuid, ''616cd60a-5d06-4451-8e85-9fcc583f2774''::uuid]))))'),
 ('school_bulletin_v2_policy_versions','s4g6a_policy_pilot','CHECK (((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid) AND (school_year_id = ''9583e1c8-528e-42f8-ac43-197da5a988d0''::uuid) AND (class_id = ''87c9efab-0a3d-4926-b713-cea0e35c0e32''::uuid) AND (period_id = ''1908827c-7349-442c-9ff8-8ff33835636e''::uuid) AND (required_fields = ''["subject_appreciations", "general_appreciation"]''::jsonb)))'),
 ('school_bulletin_v2_snapshots','s4g6a_snapshot_pilot','CHECK (((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid) AND (school_year_id = ''9583e1c8-528e-42f8-ac43-197da5a988d0''::uuid) AND (class_id = ''87c9efab-0a3d-4926-b713-cea0e35c0e32''::uuid) AND (period_id = ''1908827c-7349-442c-9ff8-8ff33835636e''::uuid) AND (student_id = ''3610b265-040c-48b8-8a52-15da7d2185be''::uuid)))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_class_id_check','CHECK ((class_id = ''87c9efab-0a3d-4926-b713-cea0e35c0e32''::uuid))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_period_id_check','CHECK ((period_id = ''1908827c-7349-442c-9ff8-8ff33835636e''::uuid))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_school_id_check','CHECK ((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_school_year_id_check','CHECK ((school_year_id = ''9583e1c8-528e-42f8-ac43-197da5a988d0''::uuid))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_student_id_check','CHECK ((student_id = ''3610b265-040c-48b8-8a52-15da7d2185be''::uuid))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_subject_id_check','CHECK ((subject_id = ANY (ARRAY[''b1b1bf50-7a05-4d24-b0f6-296d603703f8''::uuid, ''4fd42dc1-7cfd-4a80-b20c-4b673a2dcf7d''::uuid])))'),
 ('school_bulletin_v2_subject_visa_events','school_bulletin_v2_subject_visa_events_teacher_id_check','CHECK ((teacher_id = ''d93e36b4-c161-4855-a825-8978ecd7b744''::uuid))'),
 ('school_student_identity_events','school_student_identity_events_actor_id_check','CHECK ((actor_id = ''616cd60a-5d06-4451-8e85-9fcc583f2774''::uuid))'),
 ('school_student_identity_events','school_student_identity_events_class_id_check','CHECK ((class_id = ''87c9efab-0a3d-4926-b713-cea0e35c0e32''::uuid))'),
 ('school_student_identity_events','school_student_identity_events_school_id_check','CHECK ((school_id = ''815e981c-b28a-4007-8f1a-7c5d53b7923e''::uuid))'),
 ('school_student_identity_events','school_student_identity_events_school_year_id_check','CHECK ((school_year_id = ''9583e1c8-528e-42f8-ac43-197da5a988d0''::uuid))'),
 ('school_student_identity_events','school_student_identity_events_student_id_check','CHECK ((student_id = ''3610b265-040c-48b8-8a52-15da7d2185be''::uuid))')
 ) AS v(table_name,constraint_name,definition) LOOP
 IF NOT EXISTS(SELECT 1 FROM pg_constraint c JOIN pg_class t ON t.oid=c.conrelid JOIN pg_namespace n ON n.oid=t.relnamespace WHERE n.nspname='schoolnet_private' AND t.relname=item.table_name AND c.conname=item.constraint_name AND c.contype='c' AND c.convalidated AND pg_get_constraintdef(c.oid)=item.definition)
 THEN RAISE EXCEPTION 'R25_PHYSICAL_CONSTRAINT_DRIFT:%',item.constraint_name;END IF;
 END LOOP;
END $guard$;
ALTER TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes ADD CONSTRAINT r25_ped_one_scope_per_student_period UNIQUE(school_id,school_year_id,class_id,period_id,student_id);
ALTER TABLE schoolnet_private.school_bulletin_v2_policy_versions ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_policy_versions ON schoolnet_private.school_bulletin_v2_policy_versions(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_snapshots ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_snapshots ON schoolnet_private.school_bulletin_v2_snapshots(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_cases ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_cases ON schoolnet_private.school_bulletin_v2_cases(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_events ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_events ON schoolnet_private.school_bulletin_v2_events(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_subject_visa_events ON schoolnet_private.school_bulletin_v2_subject_visa_events(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_council_events ON schoolnet_private.school_bulletin_v2_council_events(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_student_identity_events ADD COLUMN r25_scope_id uuid REFERENCES schoolnet_private.school_bulletin_r25_pedagogical_scopes(id) ON DELETE RESTRICT;
CREATE INDEX r25_scope_identity_events ON schoolnet_private.school_student_identity_events(r25_scope_id) WHERE r25_scope_id IS NOT NULL;
ALTER TABLE schoolnet_private.school_bulletin_v2_cases DROP CONSTRAINT s4g6a_case_pilot, ADD CONSTRAINT s4g6a_case_pilot CHECK ((r25_scope_id IS NULL AND (((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid) AND (school_year_id = '9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid) AND (class_id = '87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid) AND (period_id = '1908827c-7349-442c-9ff8-8ff33835636e'::uuid) AND (student_id = '3610b265-040c-48b8-8a52-15da7d2185be'::uuid) AND (publication_authorizer_id IS NULL)))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events DROP CONSTRAINT school_bulletin_v2_council_events_check, ADD CONSTRAINT school_bulletin_v2_council_events_check CHECK ((r25_scope_id IS NULL AND ((((action = 'proposed'::text) AND (actor_id = 'd93e36b4-c161-4855-a825-8978ecd7b744'::uuid)) OR ((action = ANY (ARRAY['confirmed'::text, 'returned'::text])) AND (actor_id = '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid))))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events DROP CONSTRAINT school_bulletin_v2_council_events_class_id_check, ADD CONSTRAINT school_bulletin_v2_council_events_class_id_check CHECK ((r25_scope_id IS NULL AND ((class_id = '87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events DROP CONSTRAINT school_bulletin_v2_council_events_period_id_check, ADD CONSTRAINT school_bulletin_v2_council_events_period_id_check CHECK ((r25_scope_id IS NULL AND ((period_id = '1908827c-7349-442c-9ff8-8ff33835636e'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events DROP CONSTRAINT school_bulletin_v2_council_events_school_id_check, ADD CONSTRAINT school_bulletin_v2_council_events_school_id_check CHECK ((r25_scope_id IS NULL AND ((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events DROP CONSTRAINT school_bulletin_v2_council_events_school_year_id_check, ADD CONSTRAINT school_bulletin_v2_council_events_school_year_id_check CHECK ((r25_scope_id IS NULL AND ((school_year_id = '9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_council_events DROP CONSTRAINT school_bulletin_v2_council_events_student_id_check, ADD CONSTRAINT school_bulletin_v2_council_events_student_id_check CHECK ((r25_scope_id IS NULL AND ((student_id = '3610b265-040c-48b8-8a52-15da7d2185be'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_events DROP CONSTRAINT s4g6a_event_pilot, ADD CONSTRAINT s4g6a_event_pilot CHECK ((r25_scope_id IS NULL AND (((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid) AND (actor_id = ANY (ARRAY['d93e36b4-c161-4855-a825-8978ecd7b744'::uuid, '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid]))))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_policy_versions DROP CONSTRAINT s4g6a_policy_pilot, ADD CONSTRAINT s4g6a_policy_pilot CHECK ((r25_scope_id IS NULL AND (((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid) AND (school_year_id = '9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid) AND (class_id = '87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid) AND (period_id = '1908827c-7349-442c-9ff8-8ff33835636e'::uuid) AND (required_fields = '["subject_appreciations", "general_appreciation"]'::jsonb)))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_snapshots DROP CONSTRAINT s4g6a_snapshot_pilot, ADD CONSTRAINT s4g6a_snapshot_pilot CHECK ((r25_scope_id IS NULL AND (((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid) AND (school_year_id = '9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid) AND (class_id = '87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid) AND (period_id = '1908827c-7349-442c-9ff8-8ff33835636e'::uuid) AND (student_id = '3610b265-040c-48b8-8a52-15da7d2185be'::uuid)))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_class_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_class_id_check CHECK ((r25_scope_id IS NULL AND ((class_id = '87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_period_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_period_id_check CHECK ((r25_scope_id IS NULL AND ((period_id = '1908827c-7349-442c-9ff8-8ff33835636e'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_school_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_school_id_check CHECK ((r25_scope_id IS NULL AND ((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_school_year_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_school_year_id_check CHECK ((r25_scope_id IS NULL AND ((school_year_id = '9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_student_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_student_id_check CHECK ((r25_scope_id IS NULL AND ((student_id = '3610b265-040c-48b8-8a52-15da7d2185be'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_subject_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_subject_id_check CHECK ((r25_scope_id IS NULL AND ((subject_id = ANY (ARRAY['b1b1bf50-7a05-4d24-b0f6-296d603703f8'::uuid, '4fd42dc1-7cfd-4a80-b20c-4b673a2dcf7d'::uuid])))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_bulletin_v2_subject_visa_events DROP CONSTRAINT school_bulletin_v2_subject_visa_events_teacher_id_check, ADD CONSTRAINT school_bulletin_v2_subject_visa_events_teacher_id_check CHECK ((r25_scope_id IS NULL AND ((teacher_id = 'd93e36b4-c161-4855-a825-8978ecd7b744'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_student_identity_events DROP CONSTRAINT school_student_identity_events_actor_id_check, ADD CONSTRAINT school_student_identity_events_actor_id_check CHECK ((r25_scope_id IS NULL AND ((actor_id = '616cd60a-5d06-4451-8e85-9fcc583f2774'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_student_identity_events DROP CONSTRAINT school_student_identity_events_class_id_check, ADD CONSTRAINT school_student_identity_events_class_id_check CHECK ((r25_scope_id IS NULL AND ((class_id = '87c9efab-0a3d-4926-b713-cea0e35c0e32'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_student_identity_events DROP CONSTRAINT school_student_identity_events_school_id_check, ADD CONSTRAINT school_student_identity_events_school_id_check CHECK ((r25_scope_id IS NULL AND ((school_id = '815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_student_identity_events DROP CONSTRAINT school_student_identity_events_school_year_id_check, ADD CONSTRAINT school_student_identity_events_school_year_id_check CHECK ((r25_scope_id IS NULL AND ((school_year_id = '9583e1c8-528e-42f8-ac43-197da5a988d0'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
ALTER TABLE schoolnet_private.school_student_identity_events DROP CONSTRAINT school_student_identity_events_student_id_check, ADD CONSTRAINT school_student_identity_events_student_id_check CHECK ((r25_scope_id IS NULL AND ((student_id = '3610b265-040c-48b8-8a52-15da7d2185be'::uuid))) OR (r25_scope_id IS NOT NULL AND school_id<>'815e981c-b28a-4007-8f1a-7c5d53b7923e'::uuid));
-- Unconditional invariants that were part of the original compound CHECK.
ALTER TABLE schoolnet_private.school_bulletin_v2_cases ADD CONSTRAINT r25_case_no_legacy_authorizer CHECK(publication_authorizer_id IS NULL);
ALTER TABLE schoolnet_private.school_bulletin_v2_policy_versions ADD CONSTRAINT r25_policy_required_fields CHECK(required_fields='["subject_appreciations","general_appreciation"]'::jsonb);

-- Enforce exact scope, actor and ancestry even for owner-side inserts. API
-- roles retain no table/column permissions. Immutable evidence remains immutable.
CREATE FUNCTION schoolnet_private.r25_ped_physical_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; j jsonb:=to_jsonb(NEW); c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; a schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; prior_scope uuid; prior_seq integer; expected uuid;
BEGIN
 IF TG_OP='UPDATE' AND NEW.r25_scope_id IS DISTINCT FROM OLD.r25_scope_id THEN RAISE EXCEPTION 'R25_PED_MARKER_IMMUTABLE' USING ERRCODE='42501';END IF;
 IF NEW.r25_scope_id IS NULL THEN RETURN NEW;END IF;
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=NEW.r25_scope_id FOR SHARE;
 IF NOT FOUND OR NEW.school_id IS DISTINCT FROM s.school_id OR NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';END IF;
 IF j ? 'school_year_id' AND j->>'school_year_id' IS DISTINCT FROM s.school_year_id::text
 OR j ? 'class_id' AND j->>'class_id' IS DISTINCT FROM s.class_id::text
 OR j ? 'period_id' AND j->>'period_id' IS DISTINCT FROM s.period_id::text
 OR j ? 'student_id' AND j->>'student_id' IS DISTINCT FROM s.student_id::text THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 CASE TG_TABLE_NAME
 WHEN 'school_bulletin_v2_policy_versions' THEN
  IF auth.uid() IS DISTINCT FROM s.created_by OR public.get_my_role()::text IS DISTINCT FROM 'admin' OR NEW.status<>'approved' OR NEW.approved_at IS NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
 WHEN 'school_bulletin_v2_subject_visa_events' THEN
  IF NEW.teacher_id IS DISTINCT FROM s.teacher_id OR auth.uid() IS DISTINCT FROM s.teacher_id OR NOT (NEW.subject_id=ANY(s.subject_ids)) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_bulletin_v2_subject_visa_events WHERE id=NEW.previous_id AND subject_id=NEW.subject_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_bulletin_v2_council_events' THEN
  expected:=CASE WHEN NEW.action='proposed' THEN s.teacher_id ELSE s.approver_id END;
  IF NEW.principal_mandate_id IS DISTINCT FROM s.principal_id OR NEW.actor_id IS DISTINCT FROM expected OR auth.uid() IS DISTINCT FROM expected THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_bulletin_v2_council_events WHERE id=NEW.previous_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_student_identity_events' THEN
  IF NEW.actor_id IS DISTINCT FROM s.approver_id OR auth.uid() IS DISTINCT FROM s.approver_id THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
  IF NEW.previous_id IS NOT NULL THEN SELECT r25_scope_id,sequence_no INTO prior_scope,prior_seq FROM schoolnet_private.school_student_identity_events WHERE id=NEW.previous_id; IF NOT FOUND OR prior_scope IS DISTINCT FROM s.id OR prior_seq+1<>NEW.sequence_no THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CHAIN' USING ERRCODE='42501';END IF;END IF;
 WHEN 'school_bulletin_v2_snapshots' THEN
  IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.document_revision<>1 OR NEW.source_projection->>'principalMandateId' IS DISTINCT FROM s.principal_id::text OR NEW.source_projection->'professional'->>'format' IS DISTINCT FROM 'SCHOOLNET_PROFESSIONAL_A4_V1' OR NEW.source_digest IS DISTINCT FROM encode(sha256(convert_to(NEW.source_projection::text,'UTF8')),'hex') OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions WHERE id=NEW.policy_id AND r25_scope_id=s.id AND status='approved') THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_SNAPSHOT' USING ERRCODE='42501';END IF;
 WHEN 'school_bulletin_v2_cases' THEN
  SELECT * INTO a FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=NEW.snapshot_id AND r25_scope_id=s.id;
  IF NOT FOUND OR NEW.requester_id IS DISTINCT FROM s.teacher_id OR NEW.document_revision<>1 OR NEW.publication_authorizer_id IS NOT NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  IF TG_OP='INSERT' THEN
   IF auth.uid() IS DISTINCT FROM s.teacher_id OR NEW.state<>'submitted' OR NEW.row_version<>2 OR NEW.approver_id IS NOT NULL THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  ELSE
   IF auth.uid() IS DISTINCT FROM s.approver_id OR OLD.state<>'submitted' OR OLD.row_version<>2 OR NEW.state<>'approved' OR NEW.row_version<>3 OR NEW.approver_id IS DISTINCT FROM s.approver_id OR (to_jsonb(NEW)-ARRAY['state','row_version','approver_id','updated_at']) IS DISTINCT FROM (to_jsonb(OLD)-ARRAY['state','row_version','approver_id','updated_at']) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  END IF;
 WHEN 'school_bulletin_v2_events' THEN
  SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=NEW.case_id AND r25_scope_id=s.id;
  IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_CASE' USING ERRCODE='42501';END IF;
  expected:=CASE WHEN NEW.action='approval_granted' THEN s.approver_id ELSE s.teacher_id END;
  IF NEW.actor_id IS DISTINCT FROM expected OR auth.uid() IS DISTINCT FROM expected OR NEW.reason IS NOT NULL OR NOT (
   (NEW.action='case_opened' AND c.state='submitted' AND NEW.from_state='none' AND NEW.to_state='draft' AND NEW.from_version=0 AND NEW.to_version=1)
   OR (NEW.action='review_submitted' AND c.state='submitted' AND NEW.from_state='draft' AND NEW.to_state='submitted' AND NEW.from_version=1 AND NEW.to_version=2 AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='case_opened' AND to_version=1))
   OR (NEW.action='approval_granted' AND c.state='approved' AND NEW.from_state='submitted' AND NEW.to_state='approved' AND NEW.from_version=2 AND NEW.to_version=3 AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND to_version=2))
  ) THEN RAISE EXCEPTION 'R25_PED_PHYSICAL_ACTOR' USING ERRCODE='42501';END IF;
 ELSE RAISE EXCEPTION 'R25_PED_PHYSICAL_SCOPE' USING ERRCODE='42501';
 END CASE;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_physical_guard() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_bulletin_v2_policy_versions FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_bulletin_v2_snapshots FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_bulletin_v2_cases FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_bulletin_v2_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_bulletin_v2_subject_visa_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_bulletin_v2_council_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
CREATE TRIGGER r25_ped_physical_guard BEFORE INSERT OR UPDATE ON schoolnet_private.school_student_identity_events FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_physical_guard();
-- Conservative pre-binding fence. Future terminal/abandon integration must
-- replace this fence with a closed-chain rule; no configuration escape here.
CREATE FUNCTION schoolnet_private.r25_ped_config_fence()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM 1 FROM public.schoolnet_schools WHERE id=NEW.school_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes s WHERE s.school_id=NEW.school_id AND (s.valid_until>clock_timestamp() OR EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases c WHERE c.r25_scope_id=s.id))) THEN RAISE EXCEPTION 'R25_PED_ACTIVE_SCOPE' USING ERRCODE='PT409';END IF;
 RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_config_fence() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER r25_ped_config_fence BEFORE INSERT ON schoolnet_private.school_bulletin_publication_config_versions FOR EACH ROW EXECUTE FUNCTION schoolnet_private.r25_ped_config_fence();

-- Internal-only writer gate: same school lock as configuration/binding, plus
-- the original 29-table source barrier. No unsafe user metadata.
CREATE FUNCTION schoolnet_private.r25_ped_writer_scope(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_role text,p_preparation boolean)
RETURNS schoolnet_private.school_bulletin_r25_pedagogical_scopes LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' OR p_role IS NULL OR p_role NOT IN ('teacher','approver') OR p_preparation IS NULL THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM 1 FROM public.schoolnet_schools WHERE id=p_school AND status='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions IN SHARE MODE NOWAIT;
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x WHERE x.school_id=p_school AND x.period_id=p_period AND x.class_id=p_class AND x.student_id=p_student AND auth.uid()=CASE p_role WHEN 'teacher' THEN x.teacher_id ELSE x.approver_id END;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 IF p_preparation AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id) THEN RAISE EXCEPTION 'R25_PED_CASE_ALREADY_SUBMITTED' USING ERRCODE='PT409';END IF;
 RETURN s;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_writer_scope(uuid,uuid,uuid,uuid,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION schoolnet_private.r25_ped_writer_finish(s schoolnet_private.school_bulletin_r25_pedagogical_scopes)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $f$
BEGIN
 PERFORM schoolnet_private.s4g6b25_session(false);
 IF NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_writer_finish(schoolnet_private.school_bulletin_r25_pedagogical_scopes) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_activate_policy(p_school uuid,p_scope uuid)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result uuid;
BEGIN
 IF current_setting('transaction_isolation') IS DISTINCT FROM 'read committed' THEN RAISE EXCEPTION 'R25_CONFIG_ISOLATION' USING ERRCODE='PT409';END IF;
 PERFORM schoolnet_private.r25_config_scope(p_school,true,true);
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 SELECT * INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes WHERE id=p_scope AND school_id=p_school AND created_by=auth.uid();
 IF NOT FOUND OR NOT schoolnet_private.r25_ped_valid(s) OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_policy_versions WHERE r25_scope_id=s.id) THEN RAISE EXCEPTION 'R25_PED_POLICY_EXISTS' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_policy_versions(r25_scope_id,school_id,school_year_id,class_id,period_id,revision,required_fields,status,approved_at)
 VALUES(s.id,s.school_id,s.school_year_id,s.class_id,s.period_id,'R25 specimen professional v1','["subject_appreciations","general_appreciation"]','approved',clock_timestamp()) RETURNING id INTO result;
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_activate_policy(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_subject_write(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_subject uuid,p_action text,p_digest text,p_previous uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE ps schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); sess uuid; expires bigint; a record; src jsonb; e schoolnet_private.school_bulletin_v2_subject_visa_events%ROWTYPE; new_event uuid;
BEGIN
 ps:=schoolnet_private.r25_ped_writer_scope(p_school,p_period,p_class,p_student,'teacher',true);
 IF actor IS DISTINCT FROM ps.teacher_id OR public.get_my_role()::text IS DISTINCT FROM 'teacher'
 OR p_subject IS NULL OR p_action IS NULL OR p_action NOT IN ('signed','revoked') OR p_digest IS NULL OR p_digest !~ '^[0-9a-f]{64}$'
 OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR COALESCE(claims->>'session_id','') !~ '^[0-9a-fA-F-]{36}$' OR COALESCE(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'S4G6B22_WRITE_DENIED' USING ERRCODE='42501';END IF;
 sess:=(claims->>'session_id')::uuid;expires:=(claims->>'exp')::bigint;
 IF expires<=extract(epoch FROM clock_timestamp()) OR current_setting('transaction_isolation')<>'read committed'
 THEN RAISE EXCEPTION 'S4G6B22_SESSION_EXPIRED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject);
 -- Same lock as saving this teacher's appreciation. No global locks.
 PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||p_period::text||':'||p_class::text||':'||p_student::text||':'||p_subject::text||':'||actor::text,84004));
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 SELECT * INTO STRICT a FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,p_subject);
 PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=sess AND s.user_id=actor
 AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
 IF NOT FOUND OR expires<=extract(epoch FROM clock_timestamp()) THEN RAISE EXCEPTION 'S4G6B22_SESSION_DENIED' USING ERRCODE='42501';END IF;
 src:=schoolnet_private.r25_ped_subject_source(p_school,p_period,p_class,p_student,p_subject);
 IF src->>'state' IS DISTINCT FROM 'ready' OR src->>'teacherId' IS DISTINCT FROM actor::text OR src->>'assignmentId' IS DISTINCT FROM a.assignment_id::text
 OR src->>'authorityStamp' IS DISTINCT FROM a.stamp THEN RAISE EXCEPTION 'S4G6B22_SOURCE_NOT_READY' USING ERRCODE='42501';END IF;
 IF src->>'digest' IS DISTINCT FROM p_digest THEN RAISE EXCEPTION 'S4G6B22_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 SELECT * INTO e FROM schoolnet_private.school_bulletin_v2_subject_visa_events x
 WHERE x.school_id=p_school AND x.school_year_id=a.yr AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student AND x.subject_id=p_subject
 ORDER BY x.sequence_no DESC LIMIT 1;
 IF e.id IS DISTINCT FROM p_previous THEN RAISE EXCEPTION 'S4G6B22_EVENT_CHANGED' USING ERRCODE='PT409';END IF;
 IF p_action='signed' AND e.action='signed' AND e.source_digest=p_digest
 OR p_action='revoked' AND (e.id IS NULL OR e.action<>'signed' OR e.source_digest<>p_digest OR e.teacher_id<>actor)
 THEN RAISE EXCEPTION 'S4G6B22_TRANSITION' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_subject_visa_events(r25_scope_id,school_id,school_year_id,class_id,period_id,student_id,subject_id,teacher_id,teacher_assignment_id,
 draft_id,authority_stamp,source_digest,teacher_name,sequence_no,action,previous_id)
 VALUES(ps.id,p_school,a.yr,p_class,p_period,p_student,p_subject,actor,a.assignment_id,(src->>'draftId')::uuid,a.stamp,p_digest,src->'teachers'->>0,COALESCE(e.sequence_no,0)+1,p_action,e.id)
 RETURNING id INTO new_event;
 PERFORM schoolnet_private.r25_ped_writer_finish(ps);
 RETURN jsonb_build_object('eventId',new_event,'action',p_action);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_subject_write(uuid,uuid,uuid,uuid,uuid,text,text,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_council_write(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_action text,p_expected_event uuid,p_expected_digest text,p_decision jsonb,p_reason text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE ps schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; actor uuid:=auth.uid(); claims jsonb:=auth.jwt(); sess uuid; expires bigint; yr uuid; actor_name text;
 controls jsonb; e schoolnet_private.school_bulletin_v2_council_events%ROWTYPE; mandate uuid; digest text; decision jsonb; new_id uuid; date_value date;
BEGIN
 ps:=schoolnet_private.r25_ped_writer_scope(p_school,p_period,p_class,p_student,CASE WHEN p_action='proposed' THEN 'teacher' ELSE 'approver' END,true);
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 IF p_action IS NULL OR p_action NOT IN ('proposed','confirmed','returned')
 OR (p_action='proposed' AND actor IS DISTINCT FROM ps.teacher_id)
 OR (p_action<>'proposed' AND actor IS DISTINCT FROM ps.approver_id)
 OR claims->>'sub' IS DISTINCT FROM actor::text OR claims->>'role' IS DISTINCT FROM 'authenticated'
 OR COALESCE(claims->>'session_id','') !~ '^[0-9a-fA-F-]{36}$' OR COALESCE(claims->>'exp','') !~ '^[0-9]{1,12}$'
 OR current_setting('transaction_isolation')<>'read committed'
 THEN RAISE EXCEPTION 'S4G6B23_WRITE_DENIED' USING ERRCODE='42501';END IF;
 sess:=(claims->>'session_id')::uuid;expires:=(claims->>'exp')::bigint;
 PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||p_period::text||':'||p_class::text||':'||p_student::text,84623));
 PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id=sess AND s.user_id=actor
 AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
 IF NOT FOUND OR expires<=extract(epoch FROM clock_timestamp()) THEN RAISE EXCEPTION 'S4G6B23_SESSION_DENIED' USING ERRCODE='42501';END IF;
 controls:=schoolnet_private.r25_ped_council_read(p_school,p_period,p_class,p_student);
 SELECT * INTO e FROM schoolnet_private.school_bulletin_v2_council_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.class_id=p_class AND x.period_id=p_period AND x.student_id=p_student ORDER BY x.sequence_no DESC LIMIT 1;
 IF e.id IS DISTINCT FROM p_expected_event THEN RAISE EXCEPTION 'S4G6B23_EVENT_CHANGED' USING ERRCODE='PT409';END IF;
 IF p_action='proposed' THEN
  IF controls->'canPropose' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'S4G6B23_PROPOSAL_DENIED' USING ERRCODE='42501';END IF;
  IF p_reason IS NOT NULL OR jsonb_typeof(p_decision) IS DISTINCT FROM 'object' OR NOT (p_decision ?& ARRAY['councilDate','reference','appreciation','distinction','workSanction','attendanceSanction'])
  OR (SELECT count(*) FROM jsonb_object_keys(p_decision))<>6
  OR EXISTS(SELECT 1 FROM jsonb_each(p_decision) j WHERE jsonb_typeof(j.value)<>'string')
  OR p_decision->>'councilDate' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
  OR char_length(btrim(p_decision->>'reference')) NOT BETWEEN 3 AND 120 OR char_length(btrim(p_decision->>'appreciation')) NOT BETWEEN 1 AND 1000
  OR p_decision->>'distinction' NOT IN ('none','honor_roll','honor_encouragement','honor_congratulations')
  OR p_decision->>'workSanction' NOT IN ('none','warning','reprimand') OR p_decision->>'attendanceSanction' NOT IN ('none','warning','reprimand')
  THEN RAISE EXCEPTION 'S4G6B23_INVALID_DECISION' USING ERRCODE='22023';END IF;
  date_value:=(p_decision->>'councilDate')::date;
  IF date_value<(SELECT starts_on FROM schoolnet_private.school_grading_periods WHERE id=p_period) OR date_value>current_date
  THEN RAISE EXCEPTION 'S4G6B23_INVALID_DATE' USING ERRCODE='22023';END IF;
  decision:=p_decision;
  SELECT a.mandate_id INTO STRICT mandate FROM schoolnet_private.s4g4_draft_authority(p_school,p_period,p_class,p_student,NULL) a;
  digest:=controls->>'expectedDigest';
 ELSIF p_action='confirmed' THEN
  IF controls->'canConfirm' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'S4G6B23_CONFIRMATION_DENIED' USING ERRCODE='42501';END IF;
  IF p_decision IS NOT NULL OR p_reason IS NOT NULL THEN RAISE EXCEPTION 'S4G6B23_INVALID_DECISION' USING ERRCODE='22023';END IF;
  decision:=controls->'decision';mandate:=e.principal_mandate_id;digest:=controls->>'expectedDigest';date_value:=e.council_date;
 ELSE
  IF controls->'canReturn' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'S4G6B23_RETURN_DENIED' USING ERRCODE='42501';END IF;
  IF p_decision IS NOT NULL OR p_expected_digest IS NOT NULL OR p_reason IS NULL OR char_length(btrim(p_reason)) NOT BETWEEN 5 AND 2000
  THEN RAISE EXCEPTION 'S4G6B23_RETURN_REASON' USING ERRCODE='22023';END IF;
  decision:=controls->'decision';mandate:=e.principal_mandate_id;digest:=e.source_digest;date_value:=e.council_date;
 END IF;
 IF p_action<>'returned' AND (digest IS NULL OR p_expected_digest IS DISTINCT FROM digest) THEN RAISE EXCEPTION 'S4G6B23_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 SELECT NULLIF(btrim(full_name),'') INTO actor_name FROM public.profiles WHERE id=actor;
 IF actor_name IS NULL THEN RAISE EXCEPTION 'S4G6B23_ACTOR_NAME' USING ERRCODE='42501';END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_council_events(r25_scope_id,school_id,school_year_id,class_id,period_id,student_id,actor_id,actor_name,principal_mandate_id,
 sequence_no,action,previous_id,source_digest,council_date,reference,appreciation,distinction,work_sanction,attendance_sanction,reason)
 VALUES(ps.id,p_school,yr,p_class,p_period,p_student,actor,actor_name,mandate,COALESCE(e.sequence_no,0)+1,p_action,e.id,digest,date_value,
 btrim(decision->>'reference'),btrim(decision->>'appreciation'),decision->>'distinction',decision->>'workSanction',decision->>'attendanceSanction',btrim(p_reason))
 RETURNING id INTO new_id;
 PERFORM schoolnet_private.r25_ped_writer_finish(ps);
 RETURN jsonb_build_object('eventId',new_id,'action',p_action);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_council_write(uuid,uuid,uuid,uuid,text,uuid,text,jsonb,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_identity_write(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_expected uuid,p_data jsonb,p_photo_action text,p_photo_base64 text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE ps schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; actor uuid:=auth.uid(); yr uuid; controls jsonb; e schoolnet_private.school_student_identity_events%ROWTYPE; birthday date; pic bytea; new_id uuid; next_version integer; claims jsonb:=auth.jwt();
BEGIN
 ps:=schoolnet_private.r25_ped_writer_scope(p_school,p_period,p_class,p_student,'approver',true);
 IF actor IS DISTINCT FROM ps.approver_id OR current_setting('transaction_isolation')<>'read committed'
 THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_WRITE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.r25_ped_scope(p_school,p_period,p_class,p_student);
 yr:=schoolnet_private.s4g4_read_scope(p_school,p_period,p_class);
 PERFORM pg_advisory_xact_lock(hashtextextended(p_school::text||':'||yr::text||':'||p_student::text,84624));
 PERFORM 1 FROM auth.sessions s JOIN auth.users u ON u.id=s.user_id WHERE s.id::text=claims->>'session_id' AND s.user_id=actor
 AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) AND (u.banned_until IS NULL OR u.banned_until<clock_timestamp()) AND u.deleted_at IS NULL FOR SHARE OF s,u;
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G6B24_SESSION_DENIED' USING ERRCODE='42501';END IF;
 controls:=schoolnet_private.r25_ped_identity_read(p_school,p_period,p_class,p_student);
 IF controls->'identity'->'canEdit' IS DISTINCT FROM 'true'::jsonb THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_WRITE_DENIED' USING ERRCODE='42501';END IF;
 SELECT * INTO e FROM schoolnet_private.school_student_identity_events x WHERE x.school_id=p_school AND x.school_year_id=yr AND x.student_id=p_student ORDER BY x.sequence_no DESC LIMIT 1;
 IF e.id IS DISTINCT FROM p_expected THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_CHANGED' USING ERRCODE='PT409';END IF;
 IF jsonb_typeof(p_data) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_FIELDS' USING ERRCODE='22023';END IF;
 IF NOT (p_data ?& ARRAY['officialName','nationalMatricule','birthDate','birthPlace','schoolGender','repeatingStatus','sourceReference','correctionReason'])
 OR (SELECT count(*) FROM jsonb_object_keys(p_data))<>8
 OR EXISTS(SELECT 1 FROM jsonb_each(p_data) j WHERE jsonb_typeof(j.value) NOT IN ('string','null') OR (jsonb_typeof(j.value)='string' AND (j.value#>>'{}' ~ '[[:cntrl:]]' OR btrim(j.value#>>'{}')='')))
 OR COALESCE(char_length(btrim(p_data->>'officialName')),0) NOT BETWEEN 1 AND 150
 OR COALESCE(char_length(btrim(p_data->>'sourceReference')),0) NOT BETWEEN 3 AND 120
 OR char_length(btrim(p_data->>'nationalMatricule'))>64 OR char_length(btrim(p_data->>'birthPlace'))>150
 OR COALESCE(p_data->>'schoolGender','female') NOT IN ('female','male') OR COALESCE(p_data->>'repeatingStatus','no') NOT IN ('yes','no')
 OR (e.id IS NULL AND p_data->>'correctionReason' IS NOT NULL)
 OR (e.id IS NOT NULL AND COALESCE(char_length(btrim(p_data->>'correctionReason')),0) NOT BETWEEN 5 AND 500)
 THEN RAISE EXCEPTION 'S4G6B24_IDENTITY_FIELDS' USING ERRCODE='22023';END IF;
 IF p_data->>'birthDate' IS NOT NULL THEN
  IF p_data->>'birthDate' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RAISE EXCEPTION 'S4G6B24_BIRTH_DATE' USING ERRCODE='22023';END IF;
  BEGIN birthday:=(p_data->>'birthDate')::date;
  EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN RAISE EXCEPTION 'S4G6B24_BIRTH_DATE' USING ERRCODE='22023';END;
  IF birthday<DATE '1900-01-01' OR birthday>current_date THEN RAISE EXCEPTION 'S4G6B24_BIRTH_DATE' USING ERRCODE='22023';END IF;
 END IF;
 IF p_photo_action IS NULL OR p_photo_action NOT IN ('keep','remove','replace') OR (p_photo_action<>'replace' AND p_photo_base64 IS NOT NULL) THEN RAISE EXCEPTION 'S4G6B24_PHOTO' USING ERRCODE='22023';END IF;
 IF p_photo_action='replace' THEN
  IF p_photo_base64 IS NULL OR char_length(p_photo_base64)>174764 OR p_photo_base64 !~ '^[A-Za-z0-9+/]+={0,2}$' THEN RAISE EXCEPTION 'S4G6B24_PHOTO' USING ERRCODE='22023';END IF;
  pic:=decode(p_photo_base64,'base64');
  IF octet_length(pic) NOT BETWEEN 64 AND 131072 OR substring(pic from 1 for 3)<>decode('ffd8ff','hex') OR substring(pic from octet_length(pic)-1 for 2)<>decode('ffd9','hex') THEN RAISE EXCEPTION 'S4G6B24_PHOTO' USING ERRCODE='22023';END IF;
 ELSIF p_photo_action='keep' THEN pic:=e.photo_bytes;
 END IF;
 next_version:=COALESCE(e.sequence_no,0)+1;
 IF next_version>100 THEN RAISE EXCEPTION 'S4G6B24_REVISION_LIMIT' USING ERRCODE='PT409';END IF;
 INSERT INTO schoolnet_private.school_student_identity_events(r25_scope_id,school_id,school_year_id,class_id,student_id,actor_id,sequence_no,previous_id,official_name,national_matricule,birth_date,birth_place,school_gender,repeating_status,source_reference,correction_reason,photo_bytes)
 VALUES(ps.id,p_school,yr,p_class,p_student,actor,next_version,e.id,btrim(p_data->>'officialName'),btrim(p_data->>'nationalMatricule'),birthday,btrim(p_data->>'birthPlace'),p_data->>'schoolGender',p_data->>'repeatingStatus',btrim(p_data->>'sourceReference'),btrim(p_data->>'correctionReason'),pic)
 RETURNING id INTO new_id;
 PERFORM schoolnet_private.r25_ped_writer_finish(ps);
 RETURN jsonb_build_object('eventId',new_id,'version',next_version);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_identity_write(uuid,uuid,uuid,uuid,uuid,jsonb,text,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION schoolnet_private.r25_ped_current_snapshot(c schoolnet_private.school_bulletin_v2_cases)
RETURNS schoolnet_private.school_bulletin_v2_snapshots
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'S4G4B2_DENIED' USING ERRCODE='42501'; END IF;
 PERFORM schoolnet_private.r25_ped_scope(c.school_id,c.period_id,c.class_id,c.student_id);
 PERFORM schoolnet_private.s4g4_read_scope(c.school_id,c.period_id,c.class_id);
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_v2_snapshots x
 JOIN schoolnet_private.school_bulletin_v2_policy_versions p ON p.id=x.policy_id AND p.school_id=x.school_id
 WHERE c.r25_scope_id IS NOT NULL AND x.r25_scope_id=c.r25_scope_id AND p.r25_scope_id=c.r25_scope_id AND x.id=c.snapshot_id AND x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.class_id=c.class_id
 AND x.period_id=c.period_id AND x.student_id=c.student_id AND x.document_revision=c.document_revision
 AND p.school_year_id=c.school_year_id AND p.class_id=c.class_id AND p.period_id=c.period_id AND p.status='approved'
 AND p.required_fields='["subject_appreciations","general_appreciation"]'::jsonb
 AND x.source_projection->>'projection'='schoolnet_v2_pedagogical_draft_v1'
 AND x.source_digest=encode(sha256(convert_to(x.source_projection::text,'UTF8')),'hex');
 IF NOT FOUND THEN RAISE EXCEPTION 'S4G4B2_POLICY_OR_SNAPSHOT_INVALID' USING ERRCODE='42501'; END IF;
 RETURN s;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_current_snapshot(schoolnet_private.school_bulletin_v2_cases) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_ped_approved_source(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; live jsonb;
BEGIN
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case;
 IF NOT FOUND OR c.r25_scope_id IS NULL OR c.state<>'approved' OR auth.uid() IS DISTINCT FROM c.approver_id
 OR c.requester_id IS NULL OR c.requester_id=c.approver_id OR public.get_my_role()::text IS DISTINCT FROM 'school_admin'
 THEN RAISE EXCEPTION 'S4G6B_APPROVAL_REQUIRED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.c3c3_require_school_admin(c.school_id);
 IF NOT EXISTS(SELECT 1 FROM public.profiles pr
 JOIN public.schoolnet_school_memberships m ON m.user_id=pr.id AND m.school_id=c.school_id
 WHERE pr.id=c.approver_id AND pr.role::text='school_admin' AND m.member_role='school_admin'
 AND m.status='active' AND m.revoked_at IS NULL)
 OR NOT schoolnet_private.r25_ped_has_grant(c.school_id,c.approver_id,'decide')
 OR NOT schoolnet_private.r25_ped_has_grant(c.school_id,c.requester_id,'submit')
 OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events e
 WHERE e.case_id=c.id AND e.school_id=c.school_id AND e.actor_id=c.approver_id AND e.r25_scope_id=c.r25_scope_id AND e.action='approval_granted' AND e.to_version=c.row_version)
 THEN RAISE EXCEPTION 'S4G6B_APPROVAL_REVOKED' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_ped_current_snapshot(c);
 IF c.document_revision<1 OR s.source_projection->'professional'->>'format' IS DISTINCT FROM 'SCHOOLNET_PROFESSIONAL_A4_V1' THEN RAISE EXCEPTION 'S4G6B25_FORMAT_REQUIRED' USING ERRCODE='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM schoolnet_private.school_class_principal_mandates d
 WHERE d.id::text=s.source_projection->>'principalMandateId' AND d.teacher_id=c.requester_id
 AND d.school_id=c.school_id AND d.class_id=c.class_id AND d.school_year_id=c.school_year_id
 AND schoolnet_private.s4g1_principal_effective(d.id))
 THEN RAISE EXCEPTION 'S4G6B_MANDATE_REVOKED' USING ERRCODE='42501';END IF;
 live:=schoolnet_private.r25_ped_package(c.school_id,c.period_id,c.class_id,c.student_id)->'source';
 IF encode(sha256(convert_to(live::text,'UTF8')),'hex') IS DISTINCT FROM s.source_digest
 THEN RAISE EXCEPTION 'S4G6B_OBSOLETE_SOURCE' USING ERRCODE='42501';END IF;
 RETURN jsonb_build_object('caseId',c.id,'schoolId',c.school_id,'schoolYearId',c.school_year_id,'classId',c.class_id,
 'periodId',c.period_id,'studentId',c.student_id,'snapshotId',s.id,'documentRevision',c.document_revision,
 'sourceDigest',s.source_digest,'projection',s.source_projection,'caseState',c.state);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_approved_source(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION schoolnet_private.r25_verify_approved_source(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; result jsonb;
BEGIN
 PERFORM schoolnet_private.s4g6b25_session(true);
 PERFORM schoolnet_private.s4g6b25_lock_sources();
 LOCK TABLE schoolnet_private.school_bulletin_r25_pedagogical_scopes,schoolnet_private.school_bulletin_publication_config_versions IN SHARE MODE NOWAIT;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case FOR SHARE;
 IF NOT FOUND OR c.approver_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 SELECT x.* INTO s FROM schoolnet_private.school_bulletin_r25_pedagogical_scopes x JOIN schoolnet_private.school_bulletin_publication_config_versions v ON v.id=x.configuration_id AND v.school_id=x.school_id WHERE x.id=c.r25_scope_id AND x.school_id=c.school_id AND x.school_year_id=c.school_year_id AND x.period_id=c.period_id AND x.class_id=c.class_id AND x.student_id=c.student_id AND x.teacher_id=c.requester_id AND x.approver_id=c.approver_id ORDER BY v.version DESC LIMIT 1;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM auth.users WHERE id IN(s.teacher_id,s.approver_id) ORDER BY id FOR SHARE;
 IF NOT schoolnet_private.r25_ped_valid(s) THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 result:=schoolnet_private.r25_ped_approved_source(c.id);
 IF result->'projection'->>'principalMandateId' IS DISTINCT FROM s.principal_id::text OR s.valid_until<=clock_timestamp() THEN RAISE EXCEPTION 'R25_PED_SCOPE_DENIED' USING ERRCODE='42501';END IF;
 PERFORM schoolnet_private.s4g6b25_session(false);
 RETURN result;
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_verify_approved_source(uuid) FROM PUBLIC,anon,authenticated,service_role;

-- First professional dossier, revision 1, no fake previous revision.
-- Case snapshot and two causal events are one transaction. No JSON JS roundtrip.
CREATE FUNCTION schoolnet_private.r25_ped_submit(p_school uuid,p_period uuid,p_class uuid,p_student uuid,p_key text,p_expected_digest text,p_ack_unknown boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; pol uuid; snap uuid; pkg jsonb; stamped timestamptz; k text;
BEGIN
 IF p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100 OR p_expected_digest IS NULL OR p_expected_digest !~ '^[0-9a-f]{64}$' OR p_ack_unknown IS NULL THEN RAISE EXCEPTION 'R25_PED_SUBMIT_INVALID' USING ERRCODE='22023';END IF;
 s:=schoolnet_private.r25_ped_writer_scope(p_school,p_period,p_class,p_student,'teacher',false);
 SELECT id INTO pol FROM schoolnet_private.school_bulletin_v2_policy_versions WHERE r25_scope_id=s.id AND status='approved' AND required_fields='["subject_appreciations","general_appreciation"]'::jsonb;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_POLICY_REQUIRED' USING ERRCODE='42501';END IF;
 pkg:=schoolnet_private.r25_ped_package(p_school,p_period,p_class,p_student);
 IF pkg->>'state' IS DISTINCT FROM 'ready' OR pkg->>'digest' IS DISTINCT FROM p_expected_digest OR pkg->'source'->>'principalMandateId' IS DISTINCT FROM s.principal_id::text THEN RAISE EXCEPTION 'R25_PED_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 IF (pkg->'source'->'professional'->'attendance'->>'state'='no_sessions') IS DISTINCT FROM p_ack_unknown THEN RAISE EXCEPTION 'R25_PED_ATTENDANCE_ACK' USING ERRCODE='22023';END IF;
 k:='r25-open:'||p_key;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE r25_scope_id=s.id FOR UPDATE;
 IF FOUND THEN
  IF c.state='submitted' AND c.row_version=2 AND c.open_key=k AND c.requester_id=auth.uid() AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_snapshots WHERE id=c.snapshot_id AND r25_scope_id=s.id AND source_digest=p_expected_digest) AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND idempotency_key='r25-submit:'||p_key AND to_version=2)
  THEN PERFORM schoolnet_private.r25_ped_writer_finish(s);RETURN jsonb_build_object('caseId',c.id,'state',c.state,'version',c.row_version,'replayed',true);END IF;
  RAISE EXCEPTION 'R25_PED_CASE_EXISTS' USING ERRCODE='PT409';
 END IF;
 INSERT INTO schoolnet_private.school_bulletin_v2_snapshots(r25_scope_id,school_id,school_year_id,class_id,period_id,student_id,policy_id,source_projection,source_digest,document_revision)
 VALUES(s.id,s.school_id,s.school_year_id,s.class_id,s.period_id,s.student_id,pol,pkg->'source',pkg->>'digest',1) RETURNING id INTO snap;
 INSERT INTO schoolnet_private.school_bulletin_v2_cases(r25_scope_id,school_id,school_year_id,class_id,period_id,student_id,snapshot_id,state,requester_id,row_version,open_key,document_revision)
 VALUES(s.id,s.school_id,s.school_year_id,s.class_id,s.period_id,s.student_id,snap,'submitted',s.teacher_id,2,k,1) RETURNING * INTO c;
 stamped:=clock_timestamp();
 INSERT INTO schoolnet_private.school_bulletin_v2_events(r25_scope_id,school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,created_at)
 VALUES(s.id,s.school_id,c.id,s.teacher_id,'case_opened','none','draft',0,1,k,stamped),
 (s.id,s.school_id,c.id,s.teacher_id,'review_submitted','draft','submitted',1,2,'r25-submit:'||p_key,stamped+interval '1 microsecond');
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('caseId',c.id,'state',c.state,'version',c.row_version,'replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_submit(uuid,uuid,uuid,uuid,text,text,boolean) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION schoolnet_private.r25_ped_approve(p_case uuid,p_version integer,p_key text,p_expected_digest text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog SET timezone='UTC' SET lock_timeout='2s' AS $f$
DECLARE s schoolnet_private.school_bulletin_r25_pedagogical_scopes%ROWTYPE; c schoolnet_private.school_bulletin_v2_cases%ROWTYPE; snap schoolnet_private.school_bulletin_v2_snapshots%ROWTYPE; pkg jsonb; k text;
BEGIN
 IF p_version IS DISTINCT FROM 2 OR p_key IS NULL OR char_length(p_key) NOT BETWEEN 8 AND 100 OR p_expected_digest IS NULL OR p_expected_digest !~ '^[0-9a-f]{64}$' THEN RAISE EXCEPTION 'R25_PED_APPROVE_INVALID' USING ERRCODE='22023';END IF;
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id IS NOT NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 s:=schoolnet_private.r25_ped_writer_scope(c.school_id,c.period_id,c.class_id,c.student_id,'approver',false);
 SELECT * INTO c FROM schoolnet_private.school_bulletin_v2_cases WHERE id=p_case AND r25_scope_id=s.id FOR UPDATE;
 IF NOT FOUND OR c.requester_id IS DISTINCT FROM s.teacher_id OR c.requester_id=auth.uid() THEN RAISE EXCEPTION 'R25_PED_WRITE_DENIED' USING ERRCODE='42501';END IF;
 snap:=schoolnet_private.r25_ped_current_snapshot(c);
 pkg:=schoolnet_private.r25_ped_package(c.school_id,c.period_id,c.class_id,c.student_id);
 IF pkg->>'state' IS DISTINCT FROM 'ready' OR pkg->>'digest' IS DISTINCT FROM p_expected_digest OR snap.source_digest IS DISTINCT FROM p_expected_digest OR (pkg->'source') IS DISTINCT FROM snap.source_projection THEN RAISE EXCEPTION 'R25_PED_SOURCE_CHANGED' USING ERRCODE='PT409';END IF;
 k:='r25-approve:'||p_key;
 IF c.state='approved' AND c.row_version=3 AND c.approver_id=auth.uid() AND EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='approval_granted' AND idempotency_key=k AND from_version=2 AND to_version=3) THEN PERFORM schoolnet_private.r25_ped_writer_finish(s);RETURN jsonb_build_object('caseId',c.id,'state',c.state,'version',c.row_version,'replayed',true);END IF;
 IF c.state<>'submitted' OR c.row_version<>p_version OR NOT EXISTS(SELECT 1 FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id AND r25_scope_id=s.id AND action='review_submitted' AND actor_id=s.teacher_id AND to_version=2) THEN RAISE EXCEPTION 'R25_PED_CASE_CHANGED' USING ERRCODE='PT409';END IF;
 UPDATE schoolnet_private.school_bulletin_v2_cases SET state='approved',approver_id=auth.uid(),row_version=3,updated_at=clock_timestamp() WHERE id=c.id;
 INSERT INTO schoolnet_private.school_bulletin_v2_events(r25_scope_id,school_id,case_id,actor_id,action,from_state,to_state,from_version,to_version,idempotency_key,created_at)
 VALUES(s.id,c.school_id,c.id,auth.uid(),'approval_granted','submitted','approved',2,3,k,GREATEST(clock_timestamp(),(SELECT max(created_at)+interval '1 microsecond' FROM schoolnet_private.school_bulletin_v2_events WHERE case_id=c.id)));
 PERFORM schoolnet_private.r25_ped_writer_finish(s);
 RETURN jsonb_build_object('caseId',c.id,'state','approved','version',3,'replayed',false);
END $f$;
REVOKE ALL ON FUNCTION schoolnet_private.r25_ped_approve(uuid,integer,text,text) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
