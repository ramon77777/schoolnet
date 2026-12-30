create temporary table r25_qa_results(passed integer,label text);
do $qa$
declare
 a uuid:='8a020002-0000-4000-8000-000000000001';
 b uuid:='8a020002-0000-4000-8000-000000000002';
 ca uuid:='8a020003-0000-4000-8000-000000000001';
 cb uuid:='8a020003-0000-4000-8000-000000000002';
 u uuid[]:=array(select ('8a020000-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,8)g);
 y public.school_years%rowtype;
 p1 uuid:='8a020005-0000-4000-8000-000000000001';
 p2 uuid:='8a020005-0000-4000-8000-000000000002';
 cu uuid:='8a020006-0000-4000-8000-000000000001';
 sb uuid[]:=array(select ('8a020007-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,3)g);
 n int:=0; i int; before_hash text; after_hash text;
begin
 select * into strict y from public.school_years where is_current;
 insert into schoolnet_private.school_grading_periods(id,school_id,school_year_id,code,name,starts_on,ends_on,created_by,updated_by) values
 (p1,a,y.id,'R25QA1','Période QA 1',y.starts_on,y.ends_on,u[5],u[5]),(p2,a,y.id,'R25QA2','Période QA 2',y.starts_on,y.ends_on,u[5],u[5]);
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[6])<>'YEAR_NOT_OPEN' then raise exception 'default denial';end if;n:=n+1;
 insert into schoolnet_private.r25_operational_years(school_id,school_year_id,enabled,authorized_by,reason) values(a,y.id,true,u[5],'Synthetic isolated qualification');
 if schoolnet_private.r25_operational_open_guard(a,y.id,cb,p2,u[6])<>'INVALID_SCOPE' then raise exception 'foreign class';end if;n:=n+1;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[8])<>'NO_CURRENT_OFFICIAL_ENROLLMENT' then raise exception 'foreign enrollment';end if;n:=n+1;
 insert into schoolnet_private.school_bulletin_v2_cases(school_id,school_year_id,class_id,period_id,student_id) values(a,y.id,ca,p1,u[6]);
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p1,u[6])<>'DOSSIER_ALREADY_EXISTS' then raise exception 'legacy dossier not preserved';end if;n:=n+1;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[6])<>'CURRICULUM_NOT_APPROVED' then raise exception 'missing curriculum';end if;n:=n+1;
 insert into schoolnet_private.school_official_curricula(id,school_id,school_year_id,class_id,period_id,status,approved_at,approved_by) values(cu,a,y.id,ca,p2,'approved',now(),u[1]);
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[6])<>'SUBJECTS_INVALID' then raise exception 'empty curriculum';end if;n:=n+1;
 for i in 1..3 loop
  insert into public.academic_subjects(id,code,name,school_id,created_by) values(sb[i],'R25-QA-'||i,'R25 Matière '||i,a,u[5]);
  insert into schoolnet_private.school_official_curriculum_subjects(curriculum_id,subject_id) values(cu,sb[i]);
 end loop;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[6])<>'TEACHING_ASSIGNMENT_INVALID' then raise exception 'missing teacher';end if;n:=n+1;
 for i in 1..3 loop
  insert into public.schoolnet_school_teacher_subject_assignments(school_id,class_id,school_year_id,teacher_id,subject_id,assigned_by) values(a,ca,y.id,u[2+(i%2)],sb[i],u[5]);
 end loop;
 select md5(string_agg(to_jsonb(e)::text,'' order by e.id)) into before_hash from public.student_enrollments e;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[6])<>'READY_FOR_ROLE_CHECKS' then raise exception 'multiple teachers, first student';end if;n:=n+1;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[7])<>'READY_FOR_ROLE_CHECKS' then raise exception 'multiple students';end if;n:=n+1;
 insert into schoolnet_private.school_bulletin_v2_cases(school_id,school_year_id,class_id,period_id,student_id,r25_scope_id) values(a,y.id,ca,p2,u[6],gen_random_uuid());
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[6])<>'DOSSIER_ALREADY_EXISTS' then raise exception 'duplicate R25';end if;n:=n+1;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,p2,u[7])<>'READY_FOR_ROLE_CHECKS' then raise exception 'other student blocked';end if;n:=n+1;
 if schoolnet_private.r25_operational_open_guard(b,y.id,cb,p2,u[8])<>'YEAR_NOT_OPEN' then raise exception 'other school denied';end if;n:=n+1;
 if schoolnet_private.r25_operational_open_guard(a,y.id,ca,null,u[7])<>'INVALID_SCOPE' then raise exception 'null input';end if;n:=n+1;
 if exists(select 1 from unnest(array['anon','authenticated','service_role']) x where has_table_privilege(x,'schoolnet_private.r25_operational_years','SELECT,INSERT,UPDATE,DELETE') or has_function_privilege(x,'schoolnet_private.r25_operational_open_guard(uuid,uuid,uuid,uuid,uuid)','EXECUTE')) then raise exception 'unsafe privilege';end if;n:=n+1;
 select md5(string_agg(to_jsonb(e)::text,'' order by e.id)) into after_hash from public.student_enrollments e;
 if before_hash is distinct from after_hash then raise exception 'registry modified';end if;n:=n+1;
 insert into r25_qa_results values(n,'Private opening guard: isolated rollback; not complete R25 activation qualification');
end $qa$;
select * from r25_qa_results;
