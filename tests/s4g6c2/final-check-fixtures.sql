-- Only the computed upstream professional projection is synthetic.
-- The original s4g6b25_approved_source, its digest comparison, scope,
-- current snapshot, session and mandate guards are extracted by the runner.
CREATE FUNCTION public.get_my_role() RETURNS text LANGUAGE sql STABLE AS $f$
 SELECT role FROM public.profiles WHERE id=auth.uid()
$f$;
CREATE TABLE schoolnet_private.qa_live_projection(school_id uuid,period_id uuid,class_id uuid,student_id uuid,source jsonb,PRIMARY KEY(school_id,period_id,class_id,student_id));
CREATE FUNCTION schoolnet_private.s4g6b25_package(p_school uuid,p_period uuid,p_class uuid,p_student uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER AS $f$
 SELECT jsonb_build_object('state','ready','source',source,'digest',encode(sha256(convert_to(source::text,'UTF8')),'hex'))
 FROM schoolnet_private.qa_live_projection WHERE school_id=p_school AND period_id=p_period AND class_id=p_class AND student_id=p_student
$f$;
