-- SG-11 : préparation ponctuelle autorisée, sans admission ni déplacement.
-- Par défaut, recette intégralement annulée. Ne pas rejouer après installation.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='45s';
SELECT pg_advisory_xact_lock(hashtextextended('schoolnet-sg11-pilot-6e',0));
CREATE TEMP TABLE sg11_baseline(table_name text PRIMARY KEY, expected_delta integer, data jsonb) ON COMMIT DROP;
CREATE TEMP TABLE sg11_context(key text PRIMARY KEY, id uuid) ON COMMIT DROP;
CREATE TEMP TABLE sg11_checks(label text PRIMARY KEY) ON COMMIT DROP;
GRANT SELECT,INSERT ON pg_temp.sg11_context,pg_temp.sg11_checks TO authenticated;
CREATE FUNCTION pg_temp.sg11_check(ok boolean,label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN IF ok IS DISTINCT FROM true THEN RAISE EXCEPTION 'SG11: %',label; END IF;
INSERT INTO pg_temp.sg11_checks VALUES(label); END $$;
INSERT INTO pg_temp.sg11_baseline(table_name,expected_delta) VALUES
('public.student_enrollments',0),
('public.student_enrollment_events',0),
('public.class_students',0),
('public.course_enrollments',0),
('public.public_enrollment_requests',0),
('public.profiles',0),
('public.parent_links',0),
('public.live_sessions',0),
('public.notifications',0),
('public.timetable_slots',0),
('public.classes',1),
('public.courses',1),
('public.class_teachers',1),
('public.course_teachers',1),
('public.course_subjects',1),
('public.resources',1),
('public.assessments',1),
('public.quiz_questions',5),
('public.quiz_choices',15),
('public.assessment_submissions',0),
('public.homework_submissions',0),
('schoolnet_private.sg_pedagogy_events',1);
DO $$ DECLARE r record; v jsonb; BEGIN
FOR r IN SELECT * FROM pg_temp.sg11_baseline LOOP
 EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),''[]''::jsonb) FROM %s t',r.table_name::regclass) INTO v;
 UPDATE pg_temp.sg11_baseline SET data=v WHERE table_name=r.table_name;
END LOOP;
PERFORM pg_temp.sg11_check((SELECT count(*)=1 FROM public.school_years WHERE is_current AND name='2026-2027'),'Année courante confirmée');
PERFORM pg_temp.sg11_check(NOT EXISTS(SELECT 1 FROM public.classes WHERE learning_context='free_group' AND level_id=(SELECT id FROM public.levels WHERE name='6e') AND school_year_id=(SELECT id FROM public.school_years WHERE is_current)),'Aucune classe pilote préexistante à réutiliser');
PERFORM pg_temp.sg11_check(EXISTS(SELECT 1 FROM public.profiles p JOIN auth.users u ON u.id=p.id WHERE p.id='d93e36b4-c161-4855-a825-8978ecd7b744' AND p.role='teacher' AND p.full_name='Yapi Bernard' AND u.email_confirmed_at IS NOT NULL AND (u.banned_until IS NULL OR u.banned_until<now())),'Enseignant choisi confirmé et non bloqué');
PERFORM pg_temp.sg11_check(EXISTS(SELECT 1 FROM public.profiles WHERE id='e3439979-0e07-4505-ae74-d3ca4228790c' AND role='admin'),'Acteur Super Administrateur vérifié');
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','e3439979-0e07-4505-ae74-d3ca4228790c',true);
DO $body$
DECLARE kit jsonb := $kit${"level": "6e", "capacity": 3, "teacherId": "d93e36b4-c161-4855-a825-8978ecd7b744", "teacherName": "Yapi Bernard", "subjectId": "b1b1bf50-7a05-4d24-b0f6-296d603703f8", "subjectName": "Français", "courseTitle": "Français — Compréhension de l’écrit — Pilote 6e", "resourceTitle": "Séance 1 — Un livre retrouvé (à relire)", "resourceUrl": "https://schoolnet-snowy.vercel.app/pilote/francais-6e-comprendre-un-recit.html", "assessmentTitle": "Comprendre un récit court — Séance 1", "storyTitle": "Un livre retrouvé", "story": ["Mercredi, avant le début des cours, Mariam entre dans la bibliothèque du collège. Sous une table, elle aperçoit un livre ouvert. Une petite carte portant le nom de Moussa dépasse entre les pages. Mariam referme doucement le livre et le pose sur le bureau de la bibliothécaire.", "À la récréation, Moussa arrive, inquiet. Il devait rendre ce livre le jour même. La bibliothécaire lui explique ce qui s’est passé. Soulagé, il remercie Mariam et range la carte dans son sac. Avant de partir, il vérifie sa table pour ne rien oublier. Mariam sourit : le livre pourra maintenant être prêté à un autre élève."], "questions": [{"prompt": "Quand Mariam trouve-t-elle le livre ?", "choices": ["Avant le début des cours, mercredi.", "Pendant les cours, vendredi.", "À la sortie des classes, lundi."], "correct": 0}, {"prompt": "Quel indice permet de relier le livre à Moussa ?", "choices": ["Une photographie du collège.", "Une carte portant son nom.", "Une étiquette sur son sac."], "correct": 1}, {"prompt": "Pourquoi Moussa est-il inquiet ?", "choices": ["La bibliothèque est fermée.", "Il a oublié le nom de Mariam.", "Il doit rendre le livre ce jour-là."], "correct": 2}, {"prompt": "Dans « Soulagé, il remercie Mariam », qui désigne « il » ?", "choices": ["Moussa.", "Un autre élève.", "Le professeur."], "correct": 0}, {"prompt": "Quelle leçon Moussa semble-t-il avoir retenue ?", "choices": ["Il ne faut plus emprunter de livres.", "Il faut vérifier ses affaires avant de partir.", "Il faut laisser les livres sous les tables."], "correct": 1}]}$kit$::jsonb;
cl uuid; co uuid; a uuid; r uuid; question_id uuid; question jsonb; choice jsonb; qi integer:=0; ci integer;
BEGIN
cl:=(public.admin_sg_create_group((SELECT id FROM public.levels WHERE name='6e'),3)->>'id')::uuid;
INSERT INTO pg_temp.sg11_context VALUES('class',cl);
co:=public.admin_sg_assign_course(cl,(kit->>'teacherId')::uuid,(kit->>'subjectId')::uuid,kit->>'courseTitle');
INSERT INTO pg_temp.sg11_context VALUES('course',co);
UPDATE public.courses SET description='Classe pilote de 6e : comprendre un récit court, repérer les informations et justifier une réponse. Préparation de la première séance ; contenu à relire par Yapi Bernard.' WHERE id=co;
INSERT INTO public.resources(course_id,type,title,url,visibility,created_by,is_downloadable)
VALUES(co,'link',kit->>'resourceTitle',kit->>'resourceUrl','hidden',auth.uid(),false) RETURNING id INTO r;
INSERT INTO pg_temp.sg11_context VALUES('resource',r);
INSERT INTO public.assessments(course_id,type,title,description,max_score,status,submission_mode,created_by)
VALUES(co,'quiz',kit->>'assessmentTitle','<p>Lis le récit, puis choisis une réponse par question. Chaque réponse vaut un point. Cette activité de découverte ne constitue pas une note scolaire officielle.</p><h2>Un livre retrouvé</h2><p>Mercredi, avant le début des cours, Mariam entre dans la bibliothèque du collège. Sous une table, elle aperçoit un livre ouvert. Une petite carte portant le nom de Moussa dépasse entre les pages. Mariam referme doucement le livre et le pose sur le bureau de la bibliothécaire.</p><p>À la récréation, Moussa arrive, inquiet. Il devait rendre ce livre le jour même. La bibliothécaire lui explique ce qui s’est passé. Soulagé, il remercie Mariam et range la carte dans son sac. Avant de partir, il vérifie sa table pour ne rien oublier. Mariam sourit : le livre pourra maintenant être prêté à un autre élève.</p>',5,'draft','online',auth.uid()) RETURNING id INTO a;
INSERT INTO pg_temp.sg11_context VALUES('assessment',a);
FOR question IN SELECT value FROM jsonb_array_elements(kit->'questions') LOOP
 INSERT INTO public.quiz_questions(assessment_id,question_type,prompt,order_index) VALUES(a,'mcq',question->>'prompt',qi) RETURNING id INTO question_id;
 ci:=0;
 FOR choice IN SELECT value FROM jsonb_array_elements(question->'choices') LOOP
  INSERT INTO public.quiz_choices(question_id,choice_text,is_correct,order_index) VALUES(question_id,choice#>>'{}',ci=(question->>'correct')::integer,ci);
  ci:=ci+1;
 END LOOP;
 qi:=qi+1;
END LOOP;
PERFORM pg_temp.sg11_check((SELECT learning_context='free_group' AND max_students=3 AND level_id=4 FROM public.classes WHERE id=cl),'Classe libre de 6e limitée à trois places');
PERFORM pg_temp.sg11_check(NOT EXISTS(SELECT 1 FROM public.class_students WHERE class_id=cl),'Classe vide sans déplacement');
PERFORM pg_temp.sg11_check(NOT EXISTS(SELECT 1 FROM public.course_enrollments WHERE course_id=co),'Aucune copie d’inscription de cours');
PERFORM pg_temp.sg11_check((SELECT status::text='draft' AND due_at IS NULL AND max_score=5 FROM public.assessments WHERE id=a),'Quiz en brouillon sans échéance');
PERFORM pg_temp.sg11_check((SELECT count(*)=5 FROM public.quiz_questions WHERE assessment_id=a),'Cinq questions complètes');
PERFORM pg_temp.sg11_check(NOT EXISTS(SELECT 1 FROM public.quiz_questions qq LEFT JOIN public.quiz_choices qc ON qc.question_id=qq.id WHERE qq.assessment_id=a GROUP BY qq.id HAVING count(qc.id)<>3 OR count(qc.id) FILTER(WHERE qc.is_correct)<>1),'Trois choix et une réponse correcte par question');
END $body$;
SELECT set_config('request.jwt.claim.sub','d93e36b4-c161-4855-a825-8978ecd7b744',true);
SELECT pg_temp.sg11_check(public.can_manage_course((SELECT id FROM pg_temp.sg11_context WHERE key='course')),'Yapi Bernard peut gérer son cours');
SELECT pg_temp.sg11_check(EXISTS(SELECT 1 FROM public.resources WHERE id=(SELECT id FROM pg_temp.sg11_context WHERE key='resource') AND visibility::text='hidden'),'Enseignant accède au support masqué');
SELECT pg_temp.sg11_check(EXISTS(SELECT 1 FROM public.assessments WHERE id=(SELECT id FROM pg_temp.sg11_context WHERE key='assessment') AND status::text='draft'),'Enseignant accède au brouillon');
SELECT pg_temp.sg11_check((SELECT count(*)=5 FROM public.quiz_questions WHERE assessment_id=(SELECT id FROM pg_temp.sg11_context WHERE key='assessment')),'Enseignant peut relire toutes les questions');
SELECT set_config('request.jwt.claim.sub','1fba7d80-66f6-4fd5-8f9d-89ab4b527568',true);
SELECT pg_temp.sg11_check(NOT public.can_access_course((SELECT id FROM pg_temp.sg11_context WHERE key='course')),'Autre enseignant sans accès au cours');
SELECT pg_temp.sg11_check(NOT EXISTS(SELECT 1 FROM public.assessments WHERE id=(SELECT id FROM pg_temp.sg11_context WHERE key='assessment')),'Brouillon invisible à l’autre enseignant');
RESET ROLE;
DO $$ DECLARE r record; v jsonb; BEGIN
FOR r IN SELECT * FROM pg_temp.sg11_baseline LOOP
 EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),''[]''::jsonb) FROM %s t',r.table_name::regclass) INTO v;
 PERFORM pg_temp.sg11_check(v @> r.data AND jsonb_array_length(v)=jsonb_array_length(r.data)+r.expected_delta,'Préservation des lignes et variation attendue : '||r.table_name);
END LOOP;
END $$;
SELECT jsonb_build_object('ids',(SELECT jsonb_object_agg(key,id) FROM pg_temp.sg11_context),'class',(SELECT jsonb_build_object('name',name,'context',learning_context,'capacity',max_students,'year',school_year) FROM public.classes WHERE id=(SELECT id FROM pg_temp.sg11_context WHERE key='class')),'checks',(SELECT count(*) FROM pg_temp.sg11_checks),'results',(SELECT jsonb_agg(label ORDER BY label) FROM pg_temp.sg11_checks),'protected',(SELECT jsonb_object_agg(table_name,jsonb_build_object('rows',jsonb_array_length(data),'hash',md5(data::text))) FROM pg_temp.sg11_baseline WHERE expected_delta=0)) AS preparation;
ROLLBACK;
