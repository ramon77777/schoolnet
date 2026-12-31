-- Run only in the isolated schoolnet-auth-sandbox. Entire fixture and DDL are rolled back.
begin;
-- The sandbox has no enrollment table; create only the columns used by the reader,
-- with production-equivalent primary key and class/student/year references.
create table public.student_enrollments (
  id uuid primary key, student_id uuid not null references public.profiles(id),
  class_id uuid not null references public.classes(id),
  school_year_id uuid not null references public.school_years(id),
  status text not null, unique(student_id, school_year_id)
);
alter table public.student_enrollments enable row level security;
grant usage on schema schoolnet_private to authenticated;
-- MIGRATION

do $fixture$
declare
  parent uuid; own uuid; other uuid; teacher uuid;
  current_class public.classes%rowtype;
  old_year uuid := 'f3000000-0000-4000-8000-000000000010';
  old_class uuid := 'f3000000-0000-4000-8000-000000000011';
begin
  select p.id,s.id into strict parent,own from public.parent_links l
    join public.profiles p on p.id=l.parent_id and p.role::text='parent'
    join public.profiles s on s.id=l.student_id and s.role::text='student'
    order by p.id,s.id limit 1;
  select id into strict other from public.profiles s where s.role::text='student' and s.id<>own
    and not exists(select 1 from public.parent_links pl where pl.parent_id=parent and pl.student_id=s.id)
    order by id limit 1;
  select id into strict teacher from public.profiles where role::text='teacher' limit 1;
  select * into strict current_class from public.classes where learning_context='school' limit 1;
  insert into public.school_years(id,name,starts_on,ends_on,is_current)
    values(old_year,'2091-2092','2091-09-01','2092-07-01',false);
  insert into public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id)
    values(old_class,current_class.level_id,'QA V9-F3 — classe historique','2091-2092',old_year,'school',current_class.school_id);
  insert into public.student_enrollments values
    ('f3000000-0000-4000-8000-000000000001',own,current_class.id,current_class.school_year_id,'active'),
    ('f3000000-0000-4000-8000-000000000002',own,old_class,old_year,'completed'),
    ('f3000000-0000-4000-8000-000000000003',other,current_class.id,current_class.school_year_id,'active');
  perform set_config('schoolnet.f3_parent',parent::text,true);
  perform set_config('schoolnet.f3_own',own::text,true);
  perform set_config('schoolnet.f3_other',other::text,true);
  perform set_config('schoolnet.f3_teacher',teacher::text,true);
  perform set_config('schoolnet.f3_current_label',current_class.name,true);
end $fixture$;

do $qa$
declare
  ids uuid[]:=array['f3000000-0000-4000-8000-000000000001','f3000000-0000-4000-8000-000000000002','f3000000-0000-4000-8000-000000000003','f3000000-0000-4000-8000-000000000099']::uuid[];
  actor text; c integer; label text;
begin
  if has_function_privilege('anon','public.schoolnet_family_enrollment_class_labels(uuid[])','EXECUTE')
     or has_function_privilege('anon','schoolnet_private.family_enrollment_class_labels(uuid[])','EXECUTE')
     or not has_function_privilege('authenticated','public.schoolnet_family_enrollment_class_labels(uuid[])','EXECUTE') then
    raise exception 'Function ACL incorrect';
  end if;
  foreach actor in array array['schoolnet.f3_parent','schoolnet.f3_own','schoolnet.f3_other','schoolnet.f3_teacher'] loop
    perform set_config('request.jwt.claim.sub',current_setting(actor),true);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',current_setting(actor),'role','authenticated')::text,true);
    execute 'set local role authenticated';
    select count(*) into c from public.schoolnet_family_enrollment_class_labels(ids);
    if c <> (case actor when 'schoolnet.f3_parent' then 2 when 'schoolnet.f3_own' then 2 when 'schoolnet.f3_other' then 1 else 0 end) then
      raise exception 'Role isolation failed: %',actor;
    end if;
    if actor in ('schoolnet.f3_parent','schoolnet.f3_own') then
      select class_name into label from public.schoolnet_family_enrollment_class_labels(ids) where enrollment_id=ids[2];
      if label is distinct from 'QA V9-F3 — classe historique' then raise exception 'Historical label wrong'; end if;
      select class_name into label from public.schoolnet_family_enrollment_class_labels(ids) where enrollment_id=ids[1];
      if label is distinct from current_setting('schoolnet.f3_current_label') then raise exception 'Current label wrong'; end if;
      if exists(select 1 from schoolnet_private.family_enrollment_class_labels(array[ids[3]])) then raise exception 'Private helper leaked another student'; end if;
      if exists(select 1 from public.schoolnet_family_enrollment_class_labels(array_fill(ids[1],array[201]))) then raise exception 'Batch limit not enforced'; end if;
      if exists(select 1 from public.schoolnet_family_enrollment_class_labels(array[]::uuid[])) then raise exception 'Empty results incorrect'; end if;
      if exists(select 1 from public.schoolnet_family_enrollment_class_labels(null)) then raise exception 'Null results incorrect'; end if;
      if (select count(*) from public.schoolnet_family_enrollment_class_labels(array[ids[1],ids[1]]))<>1 then raise exception 'Duplicate labels'; end if;
    end if;
    execute 'reset role';
  end loop;
  perform set_config('request.jwt.claim.sub','',true);
  perform set_config('request.jwt.claims','{}',true);
  execute 'set local role authenticated';
  if exists(select 1 from public.schoolnet_family_enrollment_class_labels(ids)) then raise exception 'No actor leaked data'; end if;
  execute 'reset role';
end $qa$;
select 'PASS: role isolation, historical/current labels, unknown id, bounded batches, duplicate and null, private helper, anonymous ACL' as result;
rollback;
