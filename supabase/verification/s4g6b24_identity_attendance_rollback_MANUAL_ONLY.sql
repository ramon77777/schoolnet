-- MANUAL ONLY: candidate B2.4 removal only while completely empty.
-- Never execute after any identity event or B2.5 dependency. Requires separate approval.
BEGIN;
SET LOCAL lock_timeout='4s';
DO $guard$ BEGIN
 IF EXISTS(SELECT 1 FROM schoolnet_private.school_student_identity_events) THEN RAISE EXCEPTION 'PRESERVE_IDENTITY_HISTORY';END IF;
 IF to_regclass('schoolnet_private.school_bulletin_v2_publications') IS NOT NULL THEN RAISE EXCEPTION 'LATER_MODULE_EXISTS';END IF;
END $guard$;
DROP FUNCTION public.schoolnet_bulletin_v2_pilot_identity_photo(uuid,uuid,uuid,uuid,uuid);
DROP FUNCTION public.schoolnet_bulletin_v2_pilot_identity_save(uuid,uuid,uuid,uuid,uuid,jsonb,text,text);
DROP FUNCTION public.schoolnet_bulletin_v2_pilot_identity_attendance(uuid,uuid,uuid,uuid);
DROP FUNCTION schoolnet_private.s4g6b24_photo_read(uuid,uuid,uuid,uuid,uuid);
DROP FUNCTION schoolnet_private.s4g6b24_identity_write(uuid,uuid,uuid,uuid,uuid,jsonb,text,text);
DROP FUNCTION schoolnet_private.s4g6b24_read(uuid,uuid,uuid,uuid);
DROP TABLE schoolnet_private.school_student_identity_events;
NOTIFY pgrst,'reload schema';
-- Deliberately rollback by default; migration history must not be modified manually.
ROLLBACK;
