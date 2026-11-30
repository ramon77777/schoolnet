-- DISPOSABLE S4-D.7 FAMILY LINKS / OPERATIONAL CAPABILITIES.
-- Uses ONLY the real GoTrue IDs created inside the isolated Docker fixture.
DO $guard$
BEGIN
 IF to_regclass('public.parent_links') IS NULL
 OR to_regclass('schoolnet_private.school_bulletin_v2_grants') IS NULL
 OR (SELECT count(*) FROM public.parent_links)<>0
 OR (SELECT count(*) FROM public.schoolnet_schools)<>2
 OR (SELECT count(*) FROM schoolnet_private.school_bulletin_v2_cases)<>0
 THEN RAISE EXCEPTION 'S4D7_REFUSES_NONEMPTY_FAMILY_OR_PUBLICATION'; END IF;
END $guard$;

INSERT INTO public.parent_links(parent_id,student_id)
 VALUES (:'parent_a'::uuid,:'student_a3'::uuid);

-- The approver/authorizer ALSO receives separate (not role-derived) mandates
-- for execution and withdrawal in the synthetic school A ONLY.
INSERT INTO schoolnet_private.school_bulletin_v2_grants(
 school_id,user_id,capability,valid_from,valid_until,mandate_verified
) VALUES
 ('00000000-0000-4000-8000-000000000010',:'approver_a'::uuid,
  'execute_publication',now()-interval '1 day',now()+interval '30 days',true),
 ('00000000-0000-4000-8000-000000000010',:'approver_a'::uuid,
  'withdraw',now()-interval '1 day',now()+interval '30 days',true);
SELECT 'S4D7_FICTIONAL_FAMILY_AND_MANDATES_READY' AS verdict;
