-- SCHOOLNET V8 S4-D.2 / PostgreSQL 17 disposable fixture ONLY.
\set ON_ERROR_STOP on
DO $$ BEGIN
  IF to_regclass('public.schoolnet_schools') IS NOT NULL THEN
    RAISE EXCEPTION 'S4D2_REQUIRES_EMPTY_DISPOSABLE_DATABASE';
  END IF;
END $$;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE anon NOLOGIN;
CREATE SCHEMA auth;
CREATE SCHEMA schoolnet_private;
GRANT USAGE ON SCHEMA auth,schoolnet_private TO authenticated;
CREATE FUNCTION auth.uid() RETURNS uuid
LANGUAGE sql STABLE SET search_path=pg_catalog
AS $$ SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
CREATE TABLE public.schoolnet_schools(id uuid PRIMARY KEY,status text);
CREATE TABLE public.schoolnet_school_memberships(
  user_id uuid,school_id uuid,member_role text,status text,revoked_at timestamptz
);
CREATE TABLE public.classes(
  id uuid PRIMARY KEY,school_id uuid,school_year_id uuid,name text,learning_context text
);
CREATE TABLE schoolnet_private.school_grading_periods(
  id uuid PRIMARY KEY,school_id uuid,school_year_id uuid
);
CREATE TABLE schoolnet_private.synthetic_previews(
  school_id uuid,period_id uuid,class_id uuid,payload jsonb,
  PRIMARY KEY(school_id,period_id,class_id)
);
CREATE TABLE public.report_cards(id uuid PRIMARY KEY,status text);
INSERT INTO public.report_cards VALUES ('00000000-0000-4000-8000-000000000099','published');
CREATE FUNCTION schoolnet_private.is_school_admin_for(p_school_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog
AS $fn$
  SELECT EXISTS(
    SELECT 1 FROM public.schoolnet_school_memberships m
    JOIN public.schoolnet_schools s ON s.id=m.school_id
    WHERE m.user_id=auth.uid() AND m.school_id=p_school_id
      AND m.member_role='school_admin' AND m.status='active'
      AND m.revoked_at IS NULL AND s.status='active'
  );
$fn$;
CREATE FUNCTION schoolnet_private.school_official_general_averages(
  p_school_id uuid,p_period_id uuid,p_class_id uuid
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog
AS $fn$
DECLARE v jsonb;
BEGIN
  IF schoolnet_private.is_school_admin_for(p_school_id) IS DISTINCT FROM true OR
    NOT EXISTS (
      SELECT 1 FROM public.classes c
      JOIN schoolnet_private.school_grading_periods per
        ON per.school_id=c.school_id AND per.school_year_id=c.school_year_id
      WHERE c.id=p_class_id AND c.school_id=p_school_id
        AND c.learning_context='school' AND per.id=p_period_id
    )
  THEN RAISE EXCEPTION 'S4D2_WRONG_CLASS_OR_PERIOD' USING ERRCODE='42501'; END IF;
  SELECT payload INTO v FROM schoolnet_private.synthetic_previews
  WHERE school_id=p_school_id AND period_id=p_period_id AND class_id=p_class_id;
  RETURN v;
END;
$fn$;
INSERT INTO public.schoolnet_schools VALUES
('00000000-0000-4000-8000-000000000001','active'),
('00000000-0000-4000-8000-000000000002','active');
INSERT INTO public.schoolnet_school_memberships VALUES
('00000000-0000-4000-8000-000000000011','00000000-0000-4000-8000-000000000001','school_admin','active',NULL),
('00000000-0000-4000-8000-000000000012','00000000-0000-4000-8000-000000000002','school_admin','active',NULL),
('00000000-0000-4000-8000-000000000013','00000000-0000-4000-8000-000000000001','teacher','active',NULL),
('00000000-0000-4000-8000-000000000014','00000000-0000-4000-8000-000000000001','school_admin','active',now());
INSERT INTO public.classes VALUES
('00000000-0000-4000-8000-000000000031','00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000051','6e A','school'),
('00000000-0000-4000-8000-000000000032','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000052','6e A','school');
INSERT INTO schoolnet_private.school_grading_periods VALUES
('00000000-0000-4000-8000-000000000041','00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000051'),
('00000000-0000-4000-8000-000000000042','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000052'),
('00000000-0000-4000-8000-000000000043','00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000051');

INSERT INTO schoolnet_private.synthetic_previews
(school_id,period_id,class_id,payload) VALUES
('00000000-0000-4000-8000-000000000001',
 '00000000-0000-4000-8000-000000000041',
 '00000000-0000-4000-8000-000000000031',
 jsonb_build_object(
  'schoolId','00000000-0000-4000-8000-000000000001',
  'schoolYearId','00000000-0000-4000-8000-000000000051',
  'periodId','00000000-0000-4000-8000-000000000041',
  'classId','00000000-0000-4000-8000-000000000031',
  'previewOnly',true,'schoolAdminScoped',true,'state','preview',
  'expectedSubjects',3,'studentCount',2,
  'students',jsonb_build_array(
    jsonb_build_object('studentId','00000000-0000-4000-8000-000000000061',
      'studentName','Fictional learner A','state','ready','averageOn20',0),
    jsonb_build_object('studentId','00000000-0000-4000-8000-000000000062',
      'studentName','Fictional learner B','state','incomplete','averageOn20',null)
  )
 )),
('00000000-0000-4000-8000-000000000002',
 '00000000-0000-4000-8000-000000000042',
 '00000000-0000-4000-8000-000000000032',
 jsonb_build_object(
  'schoolId','00000000-0000-4000-8000-000000000002',
  'schoolYearId','00000000-0000-4000-8000-000000000052',
  'periodId','00000000-0000-4000-8000-000000000042',
  'classId','00000000-0000-4000-8000-000000000032',
  'previewOnly',true,'schoolAdminScoped',true,'state','preview',
  'expectedSubjects',2,'studentCount',1,
  'students',jsonb_build_array(
    jsonb_build_object('studentId','00000000-0000-4000-8000-000000000063',
      'studentName','Fictional learner C','state','ready','averageOn20',18)
  )
 )),
('00000000-0000-4000-8000-000000000001',
 '00000000-0000-4000-8000-000000000043',
 '00000000-0000-4000-8000-000000000031',
 jsonb_build_object(
  'schoolId','00000000-0000-4000-8000-000000000001',
  'schoolYearId','00000000-0000-4000-8000-000000000051',
  'periodId','00000000-0000-4000-8000-000000000043',
  'classId','00000000-0000-4000-8000-000000000031',
  'previewOnly',true,'schoolAdminScoped',true,'state','not_configured',
  'expectedSubjects',0,'studentCount',0,'students','[]'::jsonb
 ));
\echo S4D2_SYNTHETIC_FIXTURE_READY
