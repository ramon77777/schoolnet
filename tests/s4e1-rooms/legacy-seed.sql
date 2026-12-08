-- Run after exact historical migrations, before candidate.
ALTER POLICY rooms_select_authenticated ON public.rooms USING(COALESCE((SELECT public.get_my_role())::text<>'school_admin',false));
INSERT INTO public.rooms(id,name,code,capacity) VALUES(public.qa_id(501),'Salle 01','LAB-01',30),(public.qa_id(502),'Salle 02','LAB-02',40);
INSERT INTO public.timetable_slots(id,school_year_id,class_id,course_id,teacher_id,room_id,day_of_week,starts_at,ends_at,created_by)
VALUES(public.qa_id(601),public.qa_id(201),public.qa_id(301),public.qa_id(401),public.qa_id(4),public.qa_id(501),1,'08:00','10:00',public.qa_id(1));
CREATE TABLE public.qa_legacy_baseline AS SELECT id,to_jsonb(r) AS row_value FROM public.rooms r;
CREATE TABLE public.qa_slot_baseline AS SELECT id,to_jsonb(t) AS row_value FROM public.timetable_slots t;
