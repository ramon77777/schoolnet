-- Sandbox-only recipe: 8 ephemeral passwords. Temporary synthetic registry, classes and subjects.
do $qa$
declare
 u uuid[]:=array(select ('8a020000-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,8)g);
 sch uuid[]:=array['8a020002-0000-4000-8000-000000000001','8a020002-0000-4000-8000-000000000002']::uuid[];
 roles text[]:=array['school_admin','teacher','teacher','parent','admin','student','student','student'];pw text[]:=array(select encode(extensions.gen_random_bytes(32),'hex') from generate_series(1,8));i int;
 y public.school_years%rowtype; lev bigint;
 cl uuid[]:=array['8a020003-0000-4000-8000-000000000001','8a020003-0000-4000-8000-000000000002']::uuid[];
 e uuid[]:=array(select ('8a020004-0000-4000-8000-'||lpad(g::text,12,'0'))::uuid from generate_series(1,3)g);
begin
 select * into strict y from public.school_years where is_current;select id into strict lev from public.levels order by id limit 1;
 if exists(select 1 from auth.users where id=any(u) or email like 's8-qa-%@example.invalid') or exists(select 1 from public.schoolnet_schools where id=any(sch) or code in('S8-UI-A','S8-UI-B')) then raise exception 'Fixture scope collision';end if;
 for i in 1..8 loop
  insert into auth.users(id,instance_id,email,email_confirmed_at,role,aud,created_at,updated_at,encrypted_password,confirmation_token,recovery_token,email_change_token_new,email_change,raw_app_meta_data,raw_user_meta_data,is_super_admin)
  values(u[i],'00000000-0000-0000-0000-000000000000','s8-qa-'||i||'@example.invalid',now(),'authenticated','authenticated',now(),now(),extensions.crypt(pw[i],extensions.gen_salt('bf')),'','','','', '{"provider":"email","providers":["email"]}',jsonb_build_object('full_name','S8 UI TEST '||i),false);
  insert into public.profiles(id,role,full_name) values(u[i],roles[i]::public.user_role,'S8 UI TEST '||i) on conflict(id) do update set role=excluded.role,full_name=excluded.full_name;
 end loop;
 insert into public.schoolnet_schools(id,code,name,status,created_by) values(sch[1],'S8-UI-A','S8 RECETTE A','active',u[5]),(sch[2],'S8-UI-B','S8 RECETTE B','active',u[5]);
 insert into public.schoolnet_school_memberships(school_id,user_id,member_role,assigned_by) values(sch[1],u[1],'school_admin',u[5]),(sch[1],u[2],'teacher',u[5]),(sch[1],u[3],'teacher',u[5]),(sch[1],u[6],'student',u[5]),(sch[1],u[7],'student',u[5]),(sch[2],u[8],'student',u[5]);
 insert into public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id) values(cl[1],lev,'S8 TEST A',y.name,y.id,'school',sch[1]),(cl[2],lev,'S8 TEST B',y.name,y.id,'school',sch[2]);
 insert into public.schoolnet_school_student_class_assignments(school_id,class_id,school_year_id,student_id,assigned_by) values(sch[1],cl[1],y.id,u[6],u[5]),(sch[1],cl[1],y.id,u[7],u[5]),(sch[2],cl[2],y.id,u[8],u[5]);
 if obj_description('public.student_enrollments'::regclass,'pg_class') is distinct from 'S8_TEMPORARY_RECIPE_ONLY' then raise exception 'Unexpected registry';end if;
 insert into public.student_enrollments(id,enrollment_number,student_id,school_year_id,class_id,status,enrolled_on) values(e[1],'S8-TEST-001',u[6],y.id,cl[1],'active',y.starts_on),(e[2],'S8-TEST-002',u[7],y.id,cl[1],'active',y.starts_on),(e[3],'S8-TEST-003',u[8],y.id,cl[2],'active',y.starts_on);
 insert into public.parent_links(parent_id,student_id,relation_type) values(u[4],u[6],'parent');

end $qa$;

