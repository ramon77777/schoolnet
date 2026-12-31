-- The official class table remains protected. Return only the exact authorized
-- annual enrollment ID and its class label, including historical records.
create function schoolnet_private.family_enrollment_class_labels(p_enrollment_ids uuid[])
returns table(enrollment_id uuid, class_name text)
language sql stable security definer
set search_path = pg_catalog
as $$
  select e.id, c.name::text
  from public.student_enrollments e
  join public.classes c on c.id = e.class_id
  join public.profiles me on me.id = auth.uid()
  where cardinality(p_enrollment_ids) between 1 and 200
    and e.id = any(p_enrollment_ids)
    and (
      (me.role::text = 'student' and e.student_id = me.id)
      or (me.role::text = 'parent' and exists (
        select 1 from public.parent_links pl
        where pl.parent_id = me.id and pl.student_id = e.student_id
      ))
    )
  order by e.id;
$$;

-- An invoker wrapper exposes only the narrowly checked read operation.
create function public.schoolnet_family_enrollment_class_labels(p_enrollment_ids uuid[])
returns table(enrollment_id uuid, class_name text)
language sql stable security invoker
set search_path = pg_catalog
as $$
  select * from schoolnet_private.family_enrollment_class_labels(p_enrollment_ids);
$$;

revoke all on function schoolnet_private.family_enrollment_class_labels(uuid[]) from public, anon, authenticated, service_role;
revoke all on function public.schoolnet_family_enrollment_class_labels(uuid[]) from public, anon, authenticated, service_role;
grant execute on function schoolnet_private.family_enrollment_class_labels(uuid[]) to authenticated;
grant execute on function public.schoolnet_family_enrollment_class_labels(uuid[]) to authenticated;
