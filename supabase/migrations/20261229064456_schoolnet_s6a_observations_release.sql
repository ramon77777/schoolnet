-- SCHOOLNET V9 6.A.5: qualified production migration; both exact sandbox proposals, applied together.
-- SCHOOLNET V9 6.A — sandbox candidate, no production activation.
-- No enrollment, R2.5, historical calendar, notification or family writes.
create table schoolnet_private.s6a_observations (
 id uuid primary key, school_id uuid not null references public.schoolnet_schools(id) on delete restrict,
 school_year_id uuid not null references public.school_years(id) on delete restrict,
 class_id uuid not null references public.classes(id) on delete restrict,
 student_assignment_id uuid not null references public.schoolnet_school_student_class_assignments(id) on delete restrict,
 student_id uuid not null references public.profiles(id) on delete restrict,
 author_id uuid not null references public.profiles(id) on delete restrict,
 kind text not null check(kind in ('observation','encouragement')),
 occurred_on date not null,
 body text not null check(char_length(btrim(body)) between 3 and 2000),
 state text not null default 'draft' check(state in ('draft','submitted','returned','validated')),
 row_version integer not null default 1 check(row_version>0),
 review_reason text check(review_reason is null or char_length(btrim(review_reason)) between 3 and 500),
 validated_by uuid references public.profiles(id) on delete restrict,
 validated_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check((state='validated')=(validated_by is not null and validated_at is not null)),
 check(validated_by is null or validated_by<>author_id)
);
create table schoolnet_private.s6a_observation_events (
 observation_id uuid not null references schoolnet_private.s6a_observations(id) on delete restrict,
 row_version integer not null check(row_version>0),
 action text not null check(action in ('create','edit','submit','return','validate')),
 actor_id uuid not null references public.profiles(id) on delete restrict,
 occurred_at timestamptz not null default now(),
 state_after text not null check(state_after in ('draft','submitted','returned','validated')),
 reason text,
 private_snapshot jsonb not null,
 primary key(observation_id,row_version)
);
alter table schoolnet_private.s6a_observations enable row level security;
alter table schoolnet_private.s6a_observation_events enable row level security;
revoke all on schoolnet_private.s6a_observations,schoolnet_private.s6a_observation_events from public,anon,authenticated,service_role;
create index s6a_observation_author_idx on schoolnet_private.s6a_observations(author_id,created_at desc,id);
create index s6a_observation_school_idx on schoolnet_private.s6a_observations(school_id,class_id,state,created_at desc,id);
create index s6a_observation_assignment_idx on schoolnet_private.s6a_observations(student_assignment_id);

-- Same live-session proof as S4-F; independent from that optional module.
create function schoolnet_private.s6a_actor_role()
returns text language sql stable security definer set search_path=pg_catalog as $$
 select p.role::text from public.profiles p join auth.users u on u.id=p.id
 where p.id=auth.uid() and p.role::text in ('teacher','school_admin')
 and u.deleted_at is null and (u.banned_until is null or u.banned_until<=now())
 and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 and exists(select 1 from auth.sessions ss where ss.user_id=p.id and ss.id::text=auth.jwt()->>'session_id'
 and (ss.not_after is null or ss.not_after>now()))
$$;
revoke all on function schoolnet_private.s6a_actor_role() from public,anon,authenticated,service_role;

-- Resolve authority from the SAME school/class/year and current roster. No role metadata from client.
create function schoolnet_private.s6a_scoped_assignments(p_class uuid default null)
returns table(assignment_id uuid, school_id uuid, school_year_id uuid, class_id uuid, student_id uuid,
 student_name text, school_name text, class_name text, year_name text, year_current boolean, starts_on date, ends_on date)
language sql stable security definer set search_path=pg_catalog as $$
 with actor as materialized (select auth.uid() as uid,schoolnet_private.s6a_actor_role() as role)
 select a.id,a.school_id,a.school_year_id,a.class_id,a.student_id,sp.full_name,s.name,c.name,y.name,y.is_current,y.starts_on,y.ends_on
 from public.schoolnet_school_student_class_assignments a
 join public.schoolnet_schools s on s.id=a.school_id and s.status='active'
 join public.classes c on c.id=a.class_id and c.school_id=a.school_id and c.school_year_id=a.school_year_id and c.learning_context='school'
 join public.school_years y on y.id=a.school_year_id
 join public.profiles sp on sp.id=a.student_id and sp.role::text='student'
 join public.schoolnet_school_memberships sm on sm.school_id=a.school_id and sm.user_id=a.student_id and sm.member_role='student' and sm.status='active' and sm.revoked_at is null
 cross join actor ac
 where a.status='active' and a.revoked_at is null and (p_class is null or a.class_id=p_class)
 and exists(select 1 from public.schoolnet_school_memberships m
 where m.school_id=a.school_id and m.user_id=ac.uid and m.member_role=ac.role and m.status='active' and m.revoked_at is null)
 and (ac.role='school_admin' or (ac.role='teacher' and exists(
 select 1 from public.schoolnet_school_teacher_subject_assignments t
 join public.academic_subjects subj on subj.id=t.subject_id and subj.is_active and (subj.school_id is null or subj.school_id=t.school_id)
 where t.school_id=a.school_id and t.class_id=a.class_id and t.school_year_id=a.school_year_id
 and t.teacher_id=ac.uid and t.status='active' and t.revoked_at is null)))
$$;
revoke all on function schoolnet_private.s6a_scoped_assignments(uuid) from public,anon,authenticated,service_role;

-- Lock relevant authority rows before a write. Revocations wait for in-flight commands.
create function schoolnet_private.s6a_lock_scope(p_assignment uuid)
returns schoolnet_private.s6a_observations
language plpgsql security definer set search_path=pg_catalog as $$
declare r text; a schoolnet_private.s6a_observations%rowtype; ok boolean;
begin
 perform 1 from auth.sessions ss join auth.users u on u.id=ss.user_id join public.profiles p on p.id=u.id
 where ss.user_id=auth.uid() and ss.id::text=auth.jwt()->>'session_id' for share of ss,u,p;
 r:=schoolnet_private.s6a_actor_role();
 if r is null then raise exception 'Accès refusé' using errcode='42501'; end if;
 select sa.school_id,sa.school_year_id,sa.class_id,sa.student_id,sa.id
 into a.school_id,a.school_year_id,a.class_id,a.student_id,a.student_assignment_id
 from public.schoolnet_school_student_class_assignments sa
 join public.schoolnet_schools s on s.id=sa.school_id
 join public.classes c on c.id=sa.class_id
 join public.school_years y on y.id=sa.school_year_id
 join public.profiles sp on sp.id=sa.student_id
 join public.schoolnet_school_memberships sm on sm.school_id=sa.school_id and sm.user_id=sa.student_id
 join public.schoolnet_school_memberships m on m.school_id=sa.school_id and m.user_id=auth.uid()
 where sa.id=p_assignment and sa.status='active' and sa.revoked_at is null
 and s.status='active' and c.school_id=s.id and c.school_year_id=y.id and c.learning_context='school'
 and sp.role::text='student' and sm.status='active' and sm.revoked_at is null and sm.member_role='student'
 and m.status='active' and m.revoked_at is null and m.member_role=r and y.is_current
 for share of sa,s,c,y,sp,sm,m;
 if not found then raise exception 'Accès refusé' using errcode='42501'; end if;
 if r='teacher' then
  perform 1 from public.schoolnet_school_teacher_subject_assignments t join public.academic_subjects subj on subj.id=t.subject_id
  where t.school_id=a.school_id and t.class_id=a.class_id and t.school_year_id=a.school_year_id
    and t.teacher_id=auth.uid() and t.status='active' and t.revoked_at is null and subj.is_active and (subj.school_id is null or subj.school_id=t.school_id)
  for share of t,subj;
  if not found then raise exception 'Accès refusé' using errcode='42501'; end if;
 end if;
 select exists(select 1 from schoolnet_private.s6a_scoped_assignments(a.class_id) q where q.assignment_id=p_assignment and q.year_current) into ok;
 if not ok then raise exception 'Accès refusé' using errcode='42501'; end if;
 return a;
end $$;
revoke all on function schoolnet_private.s6a_lock_scope(uuid) from public,anon,authenticated,service_role;

-- Roster: teacher only, active school year, paginated. No family contact details.
create function public.schoolnet_s6a_roster(p_class_id uuid default null,p_limit integer default 100,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 if schoolnet_private.s6a_actor_role() is distinct from 'teacher' then raise exception 'Accès refusé' using errcode='42501'; end if;
 if p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 10000 then raise exception 'Pagination invalide' using errcode='22023'; end if;
 return coalesce((select jsonb_agg(to_jsonb(x) order by x.school_name,x.class_name,x.student_name,x.assignment_id)
 from (select assignment_id,school_id,class_id,student_id,student_name,school_name,class_name,year_name,starts_on,ends_on
 from schoolnet_private.s6a_scoped_assignments(p_class_id) where year_current
 order by school_name,class_name,student_name,assignment_id limit p_limit offset p_offset)x),'[]'::jsonb);
end $$;
revoke all on function public.schoolnet_s6a_roster(uuid,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6a_roster(uuid,integer,integer) to authenticated;

create function public.schoolnet_s6a_list(p_class_id uuid default null,p_limit integer default 50,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare r text:=schoolnet_private.s6a_actor_role();
begin
 if r is null then raise exception 'Accès refusé' using errcode='42501'; end if;
 if p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 10000 then raise exception 'Pagination invalide' using errcode='22023'; end if;
 return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id) from(
 select o.id,o.student_assignment_id,o.school_id,o.class_id,o.student_id,q.student_name,q.school_name,q.class_name,q.year_name,q.year_current,
 o.kind,o.occurred_on,o.body,o.state,o.row_version,o.review_reason,o.created_at,o.updated_at,o.validated_at,
 (select p.full_name from public.profiles p where p.id=o.author_id) as author_name
 from schoolnet_private.s6a_observations o
 join schoolnet_private.s6a_scoped_assignments(p_class_id) q on q.assignment_id=o.student_assignment_id and q.school_id=o.school_id and q.school_year_id=o.school_year_id and q.class_id=o.class_id and q.student_id=o.student_id
 where (r='teacher' and o.author_id=auth.uid()) or (r='school_admin' and o.state in ('submitted','validated'))
 order by o.created_at desc,o.id limit p_limit offset p_offset)x),'[]'::jsonb);
end $$;
revoke all on function public.schoolnet_s6a_list(uuid,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6a_list(uuid,integer,integer) to authenticated;

-- History of the visible record only. Never expose previous private snapshots to the reviewer.
create function public.schoolnet_s6a_history(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare r text:=schoolnet_private.s6a_actor_role(); o schoolnet_private.s6a_observations%rowtype;
begin
 if r is null then raise exception 'Accès refusé' using errcode='42501'; end if;
 select a.* into o from schoolnet_private.s6a_observations a
 join schoolnet_private.s6a_scoped_assignments(null) q on q.assignment_id=a.student_assignment_id and q.school_id=a.school_id and q.school_year_id=a.school_year_id and q.class_id=a.class_id and q.student_id=a.student_id
 where a.id=p_id and ((r='teacher' and a.author_id=auth.uid()) or (r='school_admin' and a.state in ('submitted','validated')));
 if not found then raise exception 'Accès refusé' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('version',e.row_version,'action',e.action,'state',e.state_after,'at',e.occurred_at,'reason',e.reason) order by e.row_version)
 from schoolnet_private.s6a_observation_events e where e.observation_id=o.id and (r='teacher' or e.action in ('submit','return','validate'))),'[]'::jsonb);
end $$;
revoke all on function public.schoolnet_s6a_history(uuid) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6a_history(uuid) to authenticated;

-- Single explicit command boundary. Draft edits/returns are audited; validated records immutable.
-- p_id is an operation/client-generated UUID; no automatic duplicate insertion.
create function public.schoolnet_s6a_command(p_action text,p_id uuid,p_expected_version integer default null,
 p_assignment_id uuid default null,p_kind text default null,p_occurred_on date default null,p_body text default null,p_reason text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare r text:=schoolnet_private.s6a_actor_role(); o schoolnet_private.s6a_observations%rowtype; sc schoolnet_private.s6a_observations%rowtype; y public.school_years%rowtype; action_reason text;
begin
 if r is null then raise exception 'Accès refusé' using errcode='42501'; end if;
 if p_id is null or p_action is null or p_action not in ('create','edit','submit','return','validate') then raise exception 'Commande invalide' using errcode='22023'; end if;
 if p_action in ('create','edit','submit') and r<>'teacher' or p_action in ('return','validate') and r<>'school_admin' then raise exception 'Accès refusé' using errcode='42501'; end if;
 if p_action='create' then
  if p_expected_version is not null or p_assignment_id is null or p_reason is not null then raise exception 'Commande invalide' using errcode='22023'; end if;
  sc:=schoolnet_private.s6a_lock_scope(p_assignment_id);
 else
  if p_assignment_id is not null or p_expected_version is null then raise exception 'Commande invalide' using errcode='22023'; end if;
  select * into o from schoolnet_private.s6a_observations where id=p_id for update;
  if not found or (r='teacher' and o.author_id<>auth.uid()) or (r='school_admin' and o.author_id=auth.uid()) then raise exception 'Accès refusé' using errcode='42501'; end if;
  sc:=schoolnet_private.s6a_lock_scope(o.student_assignment_id);
  if (o.school_id,o.school_year_id,o.class_id,o.student_id) is distinct from (sc.school_id,sc.school_year_id,sc.class_id,sc.student_id) then raise exception 'Accès refusé' using errcode='42501'; end if;
  if r='school_admin' and o.state not in ('submitted','validated') then raise exception 'Accès refusé' using errcode='42501'; end if;
  if o.row_version<>p_expected_version then raise exception 'Version obsolète, actualisez' using errcode='40001'; end if;
 end if;
 if p_action in ('create','edit') then
  select * into y from public.school_years where id=sc.school_year_id;
  if p_kind is null or p_kind not in ('observation','encouragement') or p_occurred_on is null or p_occurred_on<y.starts_on
   or p_occurred_on>least(y.ends_on,current_date) or p_body is null or char_length(btrim(p_body)) not between 3 and 2000
   or p_reason is not null then raise exception 'Observation invalide' using errcode='22023'; end if;
 else
  if p_kind is not null or p_occurred_on is not null or p_body is not null then raise exception 'Commande invalide' using errcode='22023'; end if;
  if p_action='return' then
   if p_reason is null or char_length(btrim(p_reason)) not between 3 and 500 then raise exception 'Motif requis' using errcode='22023'; end if;
   action_reason:=btrim(p_reason);
  elsif p_reason is not null then raise exception 'Commande invalide' using errcode='22023'; end if;
 end if;
 if p_action='create' then
  insert into schoolnet_private.s6a_observations(id,school_id,school_year_id,class_id,student_assignment_id,student_id,author_id,kind,occurred_on,body)
  values(p_id,sc.school_id,sc.school_year_id,sc.class_id,sc.student_assignment_id,sc.student_id,auth.uid(),p_kind,p_occurred_on,btrim(p_body))
  on conflict(id) do nothing returning * into o;
  if not found then
   select * into o from schoolnet_private.s6a_observations where id=p_id and author_id=auth.uid() and student_assignment_id=p_assignment_id and school_id=sc.school_id and class_id=sc.class_id and school_year_id=sc.school_year_id and student_id=sc.student_id;
   if not found or not exists(select 1 from schoolnet_private.s6a_observation_events e where e.observation_id=p_id and e.row_version=1 and e.private_snapshot->>'kind'=p_kind and e.private_snapshot->>'occurred_on'=p_occurred_on::text and e.private_snapshot->>'body'=btrim(p_body)) then raise exception 'Commande déjà utilisée ou inaccessible' using errcode='42501'; end if;
   return jsonb_build_object('id',o.id,'state',o.state,'row_version',o.row_version,'replayed',true);
  end if;
 elsif p_action='edit' and o.state in ('draft','returned') then
  update schoolnet_private.s6a_observations set kind=p_kind,occurred_on=p_occurred_on,body=btrim(p_body),state='draft',review_reason=null,row_version=row_version+1,updated_at=now() where id=o.id returning * into o;
 elsif p_action='submit' and o.state='draft' then
  update schoolnet_private.s6a_observations set state='submitted',review_reason=null,row_version=row_version+1,updated_at=now() where id=o.id returning * into o;
 elsif p_action='return' and o.state='submitted' then
  update schoolnet_private.s6a_observations set state='returned',review_reason=action_reason,row_version=row_version+1,updated_at=now() where id=o.id returning * into o;
 elsif p_action='validate' and o.state='submitted' then
  update schoolnet_private.s6a_observations set state='validated',validated_by=auth.uid(),validated_at=now(),review_reason=null,row_version=row_version+1,updated_at=now() where id=o.id returning * into o;
 else raise exception 'Transition interdite' using errcode='22023'; end if;
 insert into schoolnet_private.s6a_observation_events(observation_id,row_version,action,actor_id,state_after,reason,private_snapshot)
 values(o.id,o.row_version,p_action,auth.uid(),o.state,action_reason,jsonb_build_object('kind',o.kind,'occurred_on',o.occurred_on,'body',o.body));
 return jsonb_build_object('id',o.id,'state',o.state,'row_version',o.row_version,'replayed',false);
end $$;
revoke all on function public.schoolnet_s6a_command(text,uuid,integer,uuid,text,date,text,text) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6a_command(text,uuid,integer,uuid,text,date,text,text) to authenticated;

-- Sandbox-only correction: business conflict is HTTP 409, never a serialization retry.
create or replace function public.schoolnet_s6a_command(p_action text,p_id uuid,p_expected_version integer default null,
 p_assignment_id uuid default null,p_kind text default null,p_occurred_on date default null,p_body text default null,p_reason text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare r text:=schoolnet_private.s6a_actor_role(); o schoolnet_private.s6a_observations%rowtype; sc schoolnet_private.s6a_observations%rowtype; y public.school_years%rowtype; action_reason text;
begin
 if r is null then raise exception 'Accès refusé' using errcode='42501'; end if;
 if p_id is null or p_action is null or p_action not in ('create','edit','submit','return','validate') then raise exception 'Commande invalide' using errcode='22023'; end if;
 if p_action in ('create','edit','submit') and r<>'teacher' or p_action in ('return','validate') and r<>'school_admin' then raise exception 'Accès refusé' using errcode='42501'; end if;
 if p_action='create' then
  if p_expected_version is not null or p_assignment_id is null or p_reason is not null then raise exception 'Commande invalide' using errcode='22023'; end if;
  sc:=schoolnet_private.s6a_lock_scope(p_assignment_id);
 else
  if p_assignment_id is not null or p_expected_version is null then raise exception 'Commande invalide' using errcode='22023'; end if;
  select * into o from schoolnet_private.s6a_observations where id=p_id for update;
  if not found or (r='teacher' and o.author_id<>auth.uid()) or (r='school_admin' and o.author_id=auth.uid()) then raise exception 'Accès refusé' using errcode='42501'; end if;
  sc:=schoolnet_private.s6a_lock_scope(o.student_assignment_id);
  if (o.school_id,o.school_year_id,o.class_id,o.student_id) is distinct from (sc.school_id,sc.school_year_id,sc.class_id,sc.student_id) then raise exception 'Accès refusé' using errcode='42501'; end if;
  if r='school_admin' and o.state not in ('submitted','validated') then raise exception 'Accès refusé' using errcode='42501'; end if;
  if o.row_version<>p_expected_version then raise exception 'Version obsolète, actualisez' using errcode='PT409'; end if;
 end if;
 if p_action in ('create','edit') then
  select * into y from public.school_years where id=sc.school_year_id;
  if p_kind is null or p_kind not in ('observation','encouragement') or p_occurred_on is null or p_occurred_on<y.starts_on
   or p_occurred_on>least(y.ends_on,current_date) or p_body is null or char_length(btrim(p_body)) not between 3 and 2000
   or p_reason is not null then raise exception 'Observation invalide' using errcode='22023'; end if;
 else
  if p_kind is not null or p_occurred_on is not null or p_body is not null then raise exception 'Commande invalide' using errcode='22023'; end if;
  if p_action='return' then
   if p_reason is null or char_length(btrim(p_reason)) not between 3 and 500 then raise exception 'Motif requis' using errcode='22023'; end if;
   action_reason:=btrim(p_reason);
  elsif p_reason is not null then raise exception 'Commande invalide' using errcode='22023'; end if;
 end if;
 if p_action='create' then
  insert into schoolnet_private.s6a_observations(id,school_id,school_year_id,class_id,student_assignment_id,student_id,author_id,kind,occurred_on,body)
  values(p_id,sc.school_id,sc.school_year_id,sc.class_id,sc.student_assignment_id,sc.student_id,auth.uid(),p_kind,p_occurred_on,btrim(p_body))
  on conflict(id) do nothing returning * into o;
  if not found then
   select * into o from schoolnet_private.s6a_observations where id=p_id and author_id=auth.uid() and student_assignment_id=p_assignment_id and school_id=sc.school_id and class_id=sc.class_id and school_year_id=sc.school_year_id and student_id=sc.student_id;
   if not found or not exists(select 1 from schoolnet_private.s6a_observation_events e where e.observation_id=p_id and e.row_version=1 and e.private_snapshot->>'kind'=p_kind and e.private_snapshot->>'occurred_on'=p_occurred_on::text and e.private_snapshot->>'body'=btrim(p_body)) then raise exception 'Commande déjà utilisée ou inaccessible' using errcode='42501'; end if;
   return jsonb_build_object('id',o.id,'state',o.state,'row_version',o.row_version,'replayed',true);
  end if;
 elsif p_action='edit' and o.state in ('draft','returned') then
  update schoolnet_private.s6a_observations set kind=p_kind,occurred_on=p_occurred_on,body=btrim(p_body),state='draft',review_reason=null,row_version=row_version+1,updated_at=now() where id=o.id returning * into o;
 elsif p_action='submit' and o.state='draft' then
  update schoolnet_private.s6a_observations set state='submitted',review_reason=null,row_version=row_version+1,updated_at=now() where id=o.id returning * into o;
 elsif p_action='return' and o.state='submitted' then
  update schoolnet_private.s6a_observations set state='returned',review_reason=action_reason,row_version=row_version+1,updated_at=now() where id=o.id returning * into o;
 elsif p_action='validate' and o.state='submitted' then
  update schoolnet_private.s6a_observations set state='validated',validated_by=auth.uid(),validated_at=now(),review_reason=null,row_version=row_version+1,updated_at=now() where id=o.id returning * into o;
 else raise exception 'Transition interdite' using errcode='22023'; end if;
 insert into schoolnet_private.s6a_observation_events(observation_id,row_version,action,actor_id,state_after,reason,private_snapshot)
 values(o.id,o.row_version,p_action,auth.uid(),o.state,action_reason,jsonb_build_object('kind',o.kind,'occurred_on',o.occurred_on,'body',o.body));
 return jsonb_build_object('id',o.id,'state',o.state,'row_version',o.row_version,'replayed',false);
end $$;
