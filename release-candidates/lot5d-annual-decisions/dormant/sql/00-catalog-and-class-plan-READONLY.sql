-- Read-only inventory; no names of pupils, no changes or approvals.
BEGIN READ ONLY;
WITH source_year AS (SELECT * FROM public.school_years WHERE is_current),
target_year AS (SELECT t.* FROM public.school_years t JOIN source_year y ON t.starts_on>y.ends_on ORDER BY t.starts_on LIMIT 1),
source_classes AS (
 SELECT c.*,l.name AS level_name,l.order_index,
    (SELECT count(*) FROM public.student_enrollments e WHERE e.class_id=c.id AND e.school_year_id=y.id AND e.status='active') AS active_dossiers
 FROM public.classes c JOIN source_year y ON c.school_year_id=y.id OR (c.school_year_id IS NULL AND c.school_year=y.name)
 JOIN public.levels l ON l.id=c.level_id
), options AS (
 SELECT c.id,c.name,c.learning_context,c.school_id,c.level_name,c.active_dossiers,c.max_students,
   v.decision,l.id AS target_level,l.name AS target_level_name
 FROM source_classes c CROSS JOIN (VALUES('repeat'),('re_enroll')) v(decision)
 LEFT JOIN LATERAL (
   SELECT id,name FROM public.levels
    WHERE (v.decision='repeat' AND id=c.level_id) OR (v.decision='re_enroll' AND order_index>c.order_index)
    ORDER BY order_index LIMIT 1
 ) l ON true
)
SELECT jsonb_build_object(
 'source_year',(SELECT name FROM source_year),
 'target_year',(SELECT name FROM target_year),
 'historic_active',(SELECT count(*) FROM public.student_enrollments e JOIN public.school_years y ON y.id=e.school_year_id WHERE e.status='active' AND NOT y.is_current),
 'targets',(SELECT jsonb_agg(jsonb_build_object(
   'source_class',o.name,'context',o.learning_context,'school',s.name,'source_level',o.level_name,
   'active_dossiers',o.active_dossiers,'decision',o.decision,'target_level',o.target_level_name,
   'source_capacity',o.max_students,'existing_target_classes',
   (SELECT coalesce(jsonb_agg(t.name ORDER BY t.name),'[]'::jsonb) FROM public.classes t JOIN target_year y ON t.school_year_id=y.id OR (t.school_year_id IS NULL AND t.school_year=y.name)
    WHERE t.learning_context=o.learning_context AND t.school_id IS NOT DISTINCT FROM o.school_id AND t.level_id=o.target_level)
 ) ORDER BY o.learning_context,s.name,o.name,o.decision) FROM options o LEFT JOIN public.schoolnet_schools s ON s.id=o.school_id),
 'candidate_installed',to_regclass('schoolnet_private.annual_execution_receipts_v9') IS NOT NULL
) AS plan;
COMMIT;
