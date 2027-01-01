-- Recette ciblée, nouvelle ressource pilote uniquement ; annulation obligatoire.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='30s';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','e3439979-0e07-4505-ae74-d3ca4228790c',true);
DO $$ DECLARE n integer; BEGIN
 UPDATE public.resources SET visibility='public_to_course'
 WHERE id='9c1f78fe-697b-45bc-8954-f5013a48de30'
 AND course_id='562add78-b4a5-4ce8-b0e9-c4b999bae415' AND visibility='hidden';
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>1 THEN RAISE EXCEPTION 'La publication ciblée doit modifier une ligne'; END IF;

 UPDATE public.resources SET visibility='public_to_course'
 WHERE id='9c1f78fe-697b-45bc-8954-f5013a48de30'
 AND course_id='562add78-b4a5-4ce8-b0e9-c4b999bae415' AND visibility='hidden';
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>0 THEN RAISE EXCEPTION 'Une vue périmée ne doit rien modifier'; END IF;

 UPDATE public.resources SET visibility='hidden'
 WHERE id='9c1f78fe-697b-45bc-8954-f5013a48de30'
 AND course_id='00000000-0000-4000-8000-000000000000' AND visibility='public_to_course';
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>0 THEN RAISE EXCEPTION 'Un autre cours ne doit rien modifier'; END IF;

 UPDATE public.resources SET visibility='hidden'
 WHERE id='9c1f78fe-697b-45bc-8954-f5013a48de30'
 AND course_id='562add78-b4a5-4ce8-b0e9-c4b999bae415' AND visibility='public_to_course';
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>1 THEN RAISE EXCEPTION 'Le masquage ciblé doit modifier une ligne'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','1fba7d80-66f6-4fd5-8f9d-89ab4b527568',true);
DO $$ DECLARE n integer; BEGIN
 UPDATE public.resources SET visibility='public_to_course'
 WHERE id='9c1f78fe-697b-45bc-8954-f5013a48de30'
 AND course_id='562add78-b4a5-4ce8-b0e9-c4b999bae415' AND visibility='hidden';
 GET DIAGNOSTICS n=ROW_COUNT;
 IF n<>0 THEN RAISE EXCEPTION 'Un enseignant non affecté ne doit rien modifier'; END IF;
 IF EXISTS(SELECT 1 FROM public.resources WHERE id='9c1f78fe-697b-45bc-8954-f5013a48de30')
 THEN RAISE EXCEPTION 'Le support doit rester inaccessible à cet enseignant'; END IF;
END $$;
RESET ROLE;
SELECT jsonb_build_object('checks',6,'result','ok','rollback',true) AS visibility_recipe;
ROLLBACK;
