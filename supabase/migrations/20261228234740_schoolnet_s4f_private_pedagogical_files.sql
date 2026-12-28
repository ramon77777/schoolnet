-- SCHOOLNET S4-F | secure pedagogical file gateway and storage policy.
-- https://anttmbhaphkhmkoqsofd.supabase.co must be replaced with the verified HTTPS project origin.
-- Storage bucket visibility is not altered by SQL. Switch via the Storage API
-- only in a coordinated maintenance release, after integration and authorization.
-- Existing historical rows and object metadata are read, never rewritten.
create or replace function schoolnet_private.s4f_v1_actor_role()
returns text language sql stable security definer set search_path=pg_catalog as $$
 select p.role::text
 from public.profiles p
 join auth.users u on u.id=p.id
 where p.id=auth.uid() and u.deleted_at is null
   and (u.banned_until is null or u.banned_until <= now())
   and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
   and exists (
     select 1 from auth.sessions s where s.user_id=p.id
       and s.id::text=auth.jwt()->>'session_id'
       and (s.not_after is null or s.not_after>now())
   )
 limit 1
$$;
revoke all on function schoolnet_private.s4f_v1_actor_role() from public, anon, authenticated;

create or replace function schoolnet_private.s4f_v1_safe_name(p_name text)
returns boolean language sql immutable set search_path=pg_catalog as $$
 select coalesce(p_name ~ '^[A-Za-z0-9_./() -]+$'
   and p_name !~ '(^|/)[.]{1,2}(/|$)' and p_name !~ '(^/|//|/$)',false)
$$;
revoke all on function schoolnet_private.s4f_v1_safe_name(text) from public, anon, authenticated;

create or replace function schoolnet_private.s4f_v1_ref_matches(p_url text,p_bucket text,p_name text)
returns boolean language sql immutable set search_path=pg_catalog as $$
 select coalesce(
   schoolnet_private.s4f_v1_safe_name(p_name)
   and p_bucket in ('homework-submissions','assessment-instructions','course-resources')
   and p_url in ('https://anttmbhaphkhmkoqsofd.supabase.co/storage/v1/object/public/'||p_bucket||'/'||p_name,
       'https://anttmbhaphkhmkoqsofd.supabase.co/storage/v1/object/public/'||p_bucket||'/'||replace(p_name,' ','%20')),false)
$$;
revoke all on function schoolnet_private.s4f_v1_ref_matches(text,text,text) from public, anon, authenticated;

create or replace function schoolnet_private.s4f_v1_teacher_course(p_course uuid,p_actor uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select exists(select 1 from public.courses c where c.id=p_course and (
    c.created_by=p_actor or exists(select 1 from public.course_teachers t
      where t.course_id=c.id and t.teacher_id=p_actor)))
$$;
revoke all on function schoolnet_private.s4f_v1_teacher_course(uuid,uuid) from public, anon, authenticated;

create or replace function schoolnet_private.s4f_v1_family_course(p_course uuid,p_role text,p_actor uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select exists(select 1 from public.course_enrollments e where e.course_id=p_course and
   ((p_role='student' and e.student_id=p_actor)
   or (p_role='parent' and exists(select 1 from public.parent_links pl
      where pl.parent_id=p_actor and pl.student_id=e.student_id))))
$$;
revoke all on function schoolnet_private.s4f_v1_family_course(uuid,text,uuid) from public, anon, authenticated;

create or replace function schoolnet_private.s4f_v1_unlinked_course(p_course uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select exists(select 1 from public.courses c where c.id=p_course)
   and not exists(select 1 from schoolnet_private.school_course_links l where l.course_id=p_course)
$$;
revoke all on function schoolnet_private.s4f_v1_unlinked_course(uuid) from public, anon, authenticated;

-- Reuse the already deployed official course authority for resources and teachers.
-- A formerly official course never falls back to a V1 entitlement.
create or replace function schoolnet_private.s4f_v1_course_teacher(p_course uuid,p_actor uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select case when schoolnet_private.s4f_v1_unlinked_course(p_course)
   then schoolnet_private.s4f_v1_teacher_course(p_course,p_actor)
   when exists(select 1 from public.courses c where c.id=p_course and c.created_by=p_actor)
   then coalesce((schoolnet_private.teacher_course_class_summary(p_course)->>'isOfficial')::boolean,false)
   else false end
$$;
revoke all on function schoolnet_private.s4f_v1_course_teacher(uuid,uuid) from public, anon, authenticated;

create or replace function schoolnet_private.s4f_v1_course_student(p_course uuid,p_role text,p_actor uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select case when schoolnet_private.s4f_v1_unlinked_course(p_course)
   then schoolnet_private.s4f_v1_family_course(p_course,p_role,p_actor)
   when p_role='student' then schoolnet_private.student_school_course_access(p_course)
   else false end
$$;
revoke all on function schoolnet_private.s4f_v1_course_student(uuid,text,uuid) from public, anon, authenticated;

create or replace function schoolnet_private.s4f_v1_unlinked_assessment(p_assessment uuid,p_course uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select schoolnet_private.s4f_v1_unlinked_course(p_course)
 and not exists(select 1 from schoolnet_private.school_assessment_links l where l.assessment_id=p_assessment)
$$;
revoke all on function schoolnet_private.s4f_v1_unlinked_assessment(uuid,uuid) from public, anon, authenticated;

-- Only these boolean policy entrypoints are callable, with identity derived from
-- the current authenticated request. The final boolean authorization RPC below derives the owner from Storage.
create or replace function schoolnet_private.s4f_v1_can_read_file(p_bucket text,p_name text,p_owner text)
returns boolean language plpgsql stable security definer set search_path=pg_catalog as $$
declare actor uuid:=auth.uid(); actor_role text:=schoolnet_private.s4f_v1_actor_role();
begin
 if actor is null or actor_role is null or p_owner is null or not schoolnet_private.s4f_v1_safe_name(p_name) then return false; end if;
 if p_bucket='homework-submissions' then
  return exists(select 1 from public.homework_submissions h join public.assessments a on a.id=h.homework_id
   where a.type::text='assignment' and a.submission_mode='file_upload'
    and schoolnet_private.s4f_v1_unlinked_assessment(a.id,a.course_id)
    and p_owner=h.student_id::text and split_part(p_name,'/',1)=h.student_id::text
    and split_part(p_name,'/',2)=h.homework_id::text
    and cardinality(string_to_array(p_name,'/'))=3
    and schoolnet_private.s4f_v1_ref_matches(h.file_url,p_bucket,p_name)
    and (actor_role='admin'
     or (actor_role='teacher' and a.created_by=actor and schoolnet_private.s4f_v1_teacher_course(a.course_id,actor))
     or (actor_role in ('student','parent') and a.status::text in ('published','closed')
        and exists(select 1 from public.course_enrollments ce where ce.course_id=a.course_id and ce.student_id=h.student_id)
        and ((actor_role='student' and h.student_id=actor)
          or (actor_role='parent' and exists(select 1 from public.parent_links pl where pl.parent_id=actor and pl.student_id=h.student_id))))));
 elsif p_bucket='assessment-instructions' then
  return exists(select 1 from public.assessments a
    where p_owner=a.created_by::text and split_part(p_name,'/',1)=p_owner
      and cardinality(string_to_array(p_name,'/'))=2
      and schoolnet_private.s4f_v1_ref_matches(a.instruction_file_url,p_bucket,p_name)
      and (actor_role='admin'
        or (actor_role='teacher' and schoolnet_private.s4f_v1_course_teacher(a.course_id,actor))
        or (schoolnet_private.s4f_v1_unlinked_assessment(a.id,a.course_id)
           and a.status::text in ('published','closed') and schoolnet_private.s4f_v1_family_course(a.course_id,actor_role,actor))));
 elsif p_bucket='course-resources' then
  return exists(select 1 from public.resources r
    where p_owner=r.created_by::text
      and ((cardinality(string_to_array(p_name,'/'))=2 and split_part(p_name,'/',1)=r.course_id::text)
       or (cardinality(string_to_array(p_name,'/'))=3 and split_part(p_name,'/',1)=p_owner and split_part(p_name,'/',2)=r.course_id::text))
      and schoolnet_private.s4f_v1_ref_matches(r.url,p_bucket,p_name)
      and (actor_role='admin'
        or (actor_role='teacher' and schoolnet_private.s4f_v1_course_teacher(r.course_id,actor))
        or (r.visibility::text='public_to_course' and schoolnet_private.s4f_v1_course_student(r.course_id,actor_role,actor))));
 end if;
 return false;
end
$$;
revoke all on function schoolnet_private.s4f_v1_can_read_file(text,text,text) from public, anon, authenticated;

-- INSERT: upsert=false. No role may upload to another user's path.
-- Course-resource path supports both the historical owner/course path and modern course path.
create or replace function schoolnet_private.s4f_v1_can_upload_file(p_bucket text,p_name text)
returns boolean language plpgsql stable security definer set search_path=pg_catalog as $$
declare actor uuid:=auth.uid(); actor_role text:=schoolnet_private.s4f_v1_actor_role(); course_key text;
begin
 if actor is null or actor_role is null or not schoolnet_private.s4f_v1_safe_name(p_name) then return false; end if;
 if p_bucket='homework-submissions' then
  return actor_role='student' and split_part(p_name,'/',1)=actor::text and cardinality(string_to_array(p_name,'/'))=3
   and exists(select 1 from public.assessments a join public.course_enrollments e on e.course_id=a.course_id
       where a.id::text=split_part(p_name,'/',2) and e.student_id=actor
       and a.type::text='assignment' and a.submission_mode='file_upload' and a.status::text='published'
       and schoolnet_private.s4f_v1_unlinked_assessment(a.id,a.course_id));
 elsif p_bucket='assessment-instructions' then
  return actor_role in ('teacher','admin') and split_part(p_name,'/',1)=actor::text and cardinality(string_to_array(p_name,'/'))=2;
 elsif p_bucket='course-resources' then
  if actor_role not in ('teacher','admin') then return false; end if;
  if cardinality(string_to_array(p_name,'/'))=2 then course_key:=split_part(p_name,'/',1);
  elsif cardinality(string_to_array(p_name,'/'))=3 and split_part(p_name,'/',1)=actor::text then course_key:=split_part(p_name,'/',2);
  else return false; end if;
  return exists(select 1 from public.courses c where c.id::text=course_key
    and (actor_role='admin' or schoolnet_private.s4f_v1_course_teacher(c.id,actor)));
 end if;
 return false;
end
$$;
revoke all on function schoolnet_private.s4f_v1_can_upload_file(text,text) from public, anon, authenticated;
grant execute on function schoolnet_private.s4f_v1_can_upload_file(text,text) to authenticated;

-- Protect file references from reassignment to an object uploaded by another
-- teacher. Preserve existing reference on ordinary title/body/score updates.
-- Server/admin remains trusted; all new internal refs from a teacher must prove
-- actual metadata ownership and canonical path. No direct modification to objects.
create or replace function schoolnet_private.s4f_v1_protect_file_reference()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid:=auth.uid(); actor_role text; new_url text; old_url text; target_bucket text; new_course uuid; old_course uuid;
begin
 if actor is null then return new; end if; -- trusted SQL/service writes only
 actor_role:=schoolnet_private.s4f_v1_actor_role();
 if TG_TABLE_NAME='assessments' then
   new_url:=NEW.instruction_file_url; target_bucket:='assessment-instructions'; new_course:=NEW.course_id;
   if TG_OP='UPDATE' then old_url:=OLD.instruction_file_url; old_course:=OLD.course_id; end if;
 elsif TG_TABLE_NAME='resources' then
   new_url:=NEW.url; target_bucket:='course-resources'; new_course:=NEW.course_id;
   if TG_OP='UPDATE' then old_url:=OLD.url; old_course:=OLD.course_id; end if;
 else raise exception 'unexpected file reference'; end if;
 if TG_OP='UPDATE' then
  if new_url is not distinct from old_url and new_course is not distinct from old_course
    and NEW.created_by is not distinct from OLD.created_by then return new; end if;
 end if;
 if (new_url is null or new_url not like 'https://anttmbhaphkhmkoqsofd.supabase.co/storage/v1/object/public/'||target_bucket||'/%')
  and (old_url is null or old_url not like 'https://anttmbhaphkhmkoqsofd.supabase.co/storage/v1/object/public/'||target_bucket||'/%') then return new; end if;
 -- Allow global admin existing write privileges. Other writers must be an active
 -- teacher/referenced owner, not a class peer who can manage a shared course.
 if actor_role='admin' then return new; end if;
 if actor_role is distinct from 'teacher' or NEW.created_by is distinct from actor
   or not schoolnet_private.s4f_v1_course_teacher(new_course,actor)
   or (TG_OP='UPDATE' and OLD.created_by is distinct from actor) then
   raise exception 'Modification de référence pédagogique non autorisée' using errcode='42501';
 end if;
 if new_url like 'https://anttmbhaphkhmkoqsofd.supabase.co/storage/v1/object/public/'||target_bucket||'/%' then
  if not exists(select 1 from storage.objects o where o.bucket_id=target_bucket
      and o.owner_id=actor::text
      and schoolnet_private.s4f_v1_ref_matches(new_url,target_bucket,o.name)
      and schoolnet_private.s4f_v1_can_upload_file(target_bucket,o.name)) then
    raise exception 'Référence de fichier invalide' using errcode='42501';
  end if;
 end if;
 return new;
end
$$;
revoke all on function schoolnet_private.s4f_v1_protect_file_reference() from public, anon, authenticated;
create trigger s4f_v1_assessment_file_reference_guard before insert or update of instruction_file_url,course_id,created_by
 on public.assessments for each row execute function schoolnet_private.s4f_v1_protect_file_reference();
create trigger s4f_v1_resource_file_reference_guard before insert or update of url,course_id,created_by
 on public.resources for each row execute function schoolnet_private.s4f_v1_protect_file_reference();

-- Gate all existing and future permissive grants. Do not touch other buckets.
drop policy if exists students_read_homework_files on storage.objects;
drop policy if exists assessment_instructions_select on storage.objects;
-- The browser must not download or sign URLs directly for these buckets.
create policy s4f_v1_file_read_guard on storage.objects as restrictive for select to authenticated
 using(bucket_id not in ('homework-submissions','assessment-instructions','course-resources'));
create policy s4f_v1_anon_guard on storage.objects as restrictive for all to anon
 using(bucket_id not in ('homework-submissions','assessment-instructions','course-resources'))
 with check(bucket_id not in ('homework-submissions','assessment-instructions','course-resources'));
create policy s4f_v1_file_insert_guard on storage.objects as restrictive for insert to authenticated
 with check(case when bucket_id in ('homework-submissions','assessment-instructions','course-resources')
      then schoolnet_private.s4f_v1_can_upload_file(bucket_id,name) else true end);
-- No historical object mutation by a client until a separate lifecycle policy
-- can verify object versioning, existing references and safe deletion.
-- All actual readers/writers inspected use upload(upsert:false).
create policy s4f_v1_file_update_guard on storage.objects as restrictive for update to authenticated
 using(bucket_id not in ('homework-submissions','assessment-instructions','course-resources'))
 with check(bucket_id not in ('homework-submissions','assessment-instructions','course-resources'));
create policy s4f_v1_file_delete_guard on storage.objects as restrictive for delete to authenticated
 using(bucket_id not in ('homework-submissions','assessment-instructions','course-resources'));

-- Authenticated caller can obtain only a boolean for their own request.
-- The owner and bucket visibility are derived from protected Storage metadata.
create function public.schoolnet_s4f_gateway_authorize(p_bucket text,p_name text)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select coalesce(auth.jwt()->>'role'='authenticated' and auth.uid() is not null
   and p_bucket in ('homework-submissions','assessment-instructions','course-resources')
   and length(p_name) between 1 and 1024 and schoolnet_private.s4f_v1_safe_name(p_name)
   and exists(select 1 from storage.objects o join storage.buckets b on b.id=o.bucket_id
       where o.bucket_id=p_bucket and o.name=p_name and not b.public
       and schoolnet_private.s4f_v1_can_read_file(o.bucket_id,o.name,o.owner_id)),false)
$$;
revoke all on function public.schoolnet_s4f_gateway_authorize(text,text) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s4f_gateway_authorize(text,text) to authenticated;
revoke execute on function schoolnet_private.s4f_v1_can_read_file(text,text,text) from authenticated;
