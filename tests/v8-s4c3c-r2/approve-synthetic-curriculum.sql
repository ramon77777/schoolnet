-- Transactional school-admin simulation on disposable PostgreSQL.
-- AUTH SHIM: current_setting is not an actual GoTrue JWT.
-- Real GoTrue / PostgREST JWT security is separately tested in CI job 1.
BEGIN;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
SELECT public.schoolnet_school_official_curriculum(
 '00000000-0000-4000-8000-000000000010',
 '00000000-0000-4000-8000-000000000040',
 '00000000-0000-4000-8000-000000000030',
 'set',
 ARRAY['00000000-0000-4000-8000-000000000050']::uuid[]);
SELECT public.schoolnet_school_official_curriculum(
 '00000000-0000-4000-8000-000000000010',
 '00000000-0000-4000-8000-000000000040',
 '00000000-0000-4000-8000-000000000030',
 'approve',
 NULL);
COMMIT;
