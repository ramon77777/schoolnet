-- Audit SG-11 : lecture seule, aucun changement de rôle ou de donnée.
SELECT jsonb_build_object(
 'class',(SELECT jsonb_build_object('id',id,'name',name,'context',learning_context,'capacity',max_students,'year',school_year,
   'students',(SELECT count(*) FROM public.class_students WHERE class_id=c.id))
   FROM public.classes c WHERE id='9cd933a3-4cab-496c-95cb-b59e19fddc59'),
 'course',(SELECT jsonb_build_object('id',co.id,'title',co.title,'status',co.status,'teacher',p.full_name,'subject',s.name)
   FROM public.courses co JOIN public.profiles p ON p.id=co.created_by
   JOIN public.course_subjects cs ON cs.course_id=co.id JOIN public.academic_subjects s ON s.id=cs.subject_id
   WHERE co.id='562add78-b4a5-4ce8-b0e9-c4b999bae415'),
 'resource',(SELECT jsonb_build_object('title',title,'visibility',visibility,'url',url) FROM public.resources WHERE id='9c1f78fe-697b-45bc-8954-f5013a48de30'),
 'assessment',(SELECT jsonb_build_object('id',a.id,'title',title,'status',status,'due_at',due_at,'max_score',max_score,
   'questions',(SELECT count(*) FROM public.quiz_questions WHERE assessment_id=a.id),
   'choices',(SELECT count(*) FROM public.quiz_choices c JOIN public.quiz_questions q ON q.id=c.question_id WHERE q.assessment_id=a.id))
   FROM public.assessments a WHERE id='b7e9c4c2-228d-4238-a11b-758d01671fb2'),
 'pilot_live_sessions',(SELECT count(*) FROM public.live_sessions WHERE course_id='562add78-b4a5-4ce8-b0e9-c4b999bae415'),
 'pilot_timetable_slots',(SELECT count(*) FROM public.timetable_slots WHERE course_id='562add78-b4a5-4ce8-b0e9-c4b999bae415'),
 'protected',jsonb_build_object(
   'enrollments',(SELECT jsonb_build_object('count',count(*),'hash',md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text)::text,'[]'))) FROM public.student_enrollments t),
   'events',(SELECT jsonb_build_object('count',count(*),'hash',md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text)::text,'[]'))) FROM public.student_enrollment_events t),
   'class_students',(SELECT jsonb_build_object('count',count(*),'hash',md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text)::text,'[]'))) FROM public.class_students t),
   'requests',(SELECT jsonb_build_object('count',count(*),'hash',md5(coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text)::text,'[]'))) FROM public.public_enrollment_requests t)
 )) AS pilot;
