-- SCHOOLNET V9 6.B.1 — sandbox candidate only.
-- Incident facts, local classification and assignment. No sanctions, family access,
-- uploads, notifications, enrollment or R2.5 writes. 6.A is a read-only dependency.
create table schoolnet_private.s6b_incidents (
 id uuid primary key,
 school_id uuid not null references public.schoolnet_schools(id) on delete restrict,
 school_year_id uuid not null references public.school_years(id) on delete restrict,
 class_id uuid not null references public.classes(id) on delete restrict,
 student_assignment_id uuid not null references public.schoolnet_school_student_class_assignments(id) on delete restrict,
 student_id uuid not null references public.profiles(id) on delete restrict,
 author_id uuid not null references public.profiles(id) on delete restrict,
 occurred_on date not null,
 body text not null check(char_length(btrim(body)) between 3 and 2000),
 state text not null default 'draft' check(state in ('draft','submitted','returned','taken_in_charge')),
 row_version integer not null default 1 check(row_version>0),
 review_reason text check(review_reason is null or char_length(btrim(review_reason)) between 3 and 500),
 severity text check(severity in ('low','moderate','high')),
 responsible_id uuid references public.profiles(id) on delete restrict,
 taken_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 constraint s6b_assignment_state check (
   (state='taken_in_charge' and severity is not null and responsible_id is not null and taken_at is not null)
   or (state<>'taken_in_charge' and severity is null and responsible_id is null and taken_at is null)
 ),
 constraint s6b_distinct_responsible check(responsible_id is null or responsible_id<>author_id),
 constraint s6b_return_reason check((state='returned')=(review_reason is not null))
);
create table schoolnet_private.s6b_incident_events (
 incident_id uuid not null references schoolnet_private.s6b_incidents(id) on delete restrict,
 row_version integer not null check(row_version>0),
 action text not null check(action in ('create','edit','submit','return','take_charge')),
 actor_id uuid not null references public.profiles(id) on delete restrict,
 occurred_at timestamptz not null default now(),
 state_after text not null check(state_after in ('draft','submitted','returned','taken_in_charge')),
 reason text,
 private_snapshot jsonb not null,
 primary key(incident_id,row_version)
);
alter table schoolnet_private.s6b_incidents enable row level security;
alter table schoolnet_private.s6b_incident_events enable row level security;
revoke all on schoolnet_private.s6b_incidents,schoolnet_private.s6b_incident_events from public,anon,authenticated,service_role;
create index s6b_incident_author_idx on schoolnet_private.s6b_incidents(author_id,created_at desc,id);
create index s6b_incident_school_idx on schoolnet_private.s6b_incidents(school_id,class_id,state,created_at desc,id);
create index s6b_incident_assignment_idx on schoolnet_private.s6b_incidents(student_assignment_id);

-- A single scope relation, shared by list/history/commands and the future private evidence gateway.
-- No independent authorization model; use 6.A's live session and exact current roster.
create function schoolnet_private.s6b_visible_incidents(p_class uuid default null)
returns table(incident_id uuid,student_name text,school_name text,class_name text,year_name text,year_current boolean)
language sql stable security definer set search_path=pg_catalog as $$
 with actor as materialized(select auth.uid() uid,schoolnet_private.s6a_actor_role() role)
 select i.id,q.student_name,q.school_name,q.class_name,q.year_name,q.year_current
 from schoolnet_private.s6b_incidents i
 join schoolnet_private.s6a_scoped_assignments(p_class) q
  on q.assignment_id=i.student_assignment_id and q.school_id=i.school_id and q.school_year_id=i.school_year_id
  and q.class_id=i.class_id and q.student_id=i.student_id
 cross join actor a
 where (a.role='teacher' and i.author_id=a.uid)
    or (a.role='school_admin' and i.author_id<>a.uid and i.state in ('submitted','taken_in_charge'))
$$;
revoke all on function schoolnet_private.s6b_visible_incidents(uuid) from public,anon,authenticated,service_role;

-- Teacher roster uses the existing schoolnet_s6a_roster RPC; no duplicate endpoint.
create function public.schoolnet_s6b_list(p_class_id uuid default null,p_limit integer default 50,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare r text:=schoolnet_private.s6a_actor_role();
begin
 if r is null then raise exception 'Accès refusé' using errcode='42501'; end if;
 if p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 10000 then
  raise exception 'Pagination invalide' using errcode='22023';
 end if;
 -- Severity and responsible identity are internal to the direction; never exposed to reporters.
 return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id) from (
  select i.id,i.student_assignment_id,i.school_id,i.class_id,i.student_id,v.student_name,v.school_name,v.class_name,v.year_name,v.year_current,
    i.occurred_on,i.body,i.state,i.row_version,i.review_reason,i.created_at,i.updated_at,
    (select p.full_name from public.profiles p where p.id=i.author_id) author_name,
    case when r='school_admin' then i.severity else null end severity,
    case when r='school_admin' then (select p.full_name from public.profiles p where p.id=i.responsible_id) else null end responsible_name,
    case when r='school_admin' then i.taken_at else null end taken_at
  from schoolnet_private.s6b_incidents i
  join schoolnet_private.s6b_visible_incidents(p_class_id) v on v.incident_id=i.id
  order by i.created_at desc,i.id limit p_limit offset p_offset
 ) x),'[]'::jsonb);
end $$;
revoke all on function public.schoolnet_s6b_list(uuid,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6b_list(uuid,integer,integer) to authenticated;

create function public.schoolnet_s6b_history(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare r text:=schoolnet_private.s6a_actor_role();
begin
 if r is null or not exists(select 1 from schoolnet_private.s6b_visible_incidents(null) v where v.incident_id=p_id) then
  raise exception 'Accès refusé' using errcode='42501';
 end if;
 -- Draft snapshots, severity and assignee identity never leave the private event table here.
 return coalesce((select jsonb_agg(jsonb_build_object('version',e.row_version,'action',e.action,
  'state',e.state_after,'at',e.occurred_at,'reason',e.reason) order by e.row_version)
  from schoolnet_private.s6b_incident_events e where e.incident_id=p_id
   and (r='teacher' or e.action in ('submit','return','take_charge'))),'[]'::jsonb);
end $$;
revoke all on function public.schoolnet_s6b_history(uuid) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6b_history(uuid) to authenticated;

-- Exact commands; no sanction, publication, escalation, assignment to a third party or closure.
-- The responsible self-assigns and explicitly classifies the fact; this is not a disciplinary decision.
create function public.schoolnet_s6b_command(
 p_action text,p_id uuid,p_expected_version integer default null,
 p_assignment_id uuid default null,p_occurred_on date default null,p_body text default null,
 p_reason text default null,p_severity text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
 r text:=schoolnet_private.s6a_actor_role();
 i schoolnet_private.s6b_incidents%rowtype;
 sc schoolnet_private.s6a_observations%rowtype;
 y public.school_years%rowtype;
 action_reason text;
begin
 if r is null then raise exception 'Accès refusé' using errcode='42501'; end if;
 if p_id is null or p_action is null or p_action not in ('create','edit','submit','return','take_charge') then
  raise exception 'Commande invalide' using errcode='22023';
 end if;
 if (p_action in ('create','edit','submit') and r<>'teacher')
    or (p_action in ('return','take_charge') and r<>'school_admin') then
  raise exception 'Accès refusé' using errcode='42501';
 end if;
 if p_action='create' then
  if p_expected_version is not null or p_assignment_id is null then raise exception 'Commande invalide' using errcode='22023'; end if;
  sc:=schoolnet_private.s6a_lock_scope(p_assignment_id);
 else
  if p_assignment_id is not null or p_expected_version is null then raise exception 'Commande invalide' using errcode='22023'; end if;
  -- Outside-school, other-author or hidden draft UUIDs cannot even select the row for update.
  select a.* into i from schoolnet_private.s6b_incidents a
  where a.id=p_id and exists(select 1 from schoolnet_private.s6b_visible_incidents(null) v where v.incident_id=a.id)
  for update of a;
  if not found then raise exception 'Accès refusé' using errcode='42501'; end if;
  sc:=schoolnet_private.s6a_lock_scope(i.student_assignment_id);
  if (i.school_id,i.school_year_id,i.class_id,i.student_id) is distinct from
     (sc.school_id,sc.school_year_id,sc.class_id,sc.student_id) then
    raise exception 'Accès refusé' using errcode='42501';
  end if;
  if i.row_version<>p_expected_version then raise exception 'Version obsolète, actualisez' using errcode='PT409'; end if;
  -- Recheck visibility after row and authority locks (concurrent return/revocation).
  if (r='teacher' and i.author_id<>auth.uid())
     or (r='school_admin' and (i.author_id=auth.uid() or i.state not in ('submitted','taken_in_charge'))) then
    raise exception 'Accès refusé' using errcode='42501';
  end if;
 end if;
 if p_action in ('create','edit') then
  select * into strict y from public.school_years where id=sc.school_year_id;
  if p_occurred_on is null or p_occurred_on<y.starts_on or p_occurred_on>least(y.ends_on,current_date)
    or p_body is null or char_length(btrim(p_body)) not between 3 and 2000
    or p_reason is not null or p_severity is not null then
   raise exception 'Fait invalide' using errcode='22023';
  end if;
 else
  if p_occurred_on is not null or p_body is not null then raise exception 'Commande invalide' using errcode='22023'; end if;
  if p_action='return' then
   if p_reason is null or char_length(btrim(p_reason)) not between 3 and 500 or p_severity is not null then
    raise exception 'Motif requis' using errcode='22023';
   end if;
   action_reason:=btrim(p_reason);
  elsif p_action='take_charge' then
   if p_severity is null or p_severity not in ('low','moderate','high') or p_reason is not null then
    raise exception 'Gravité requise' using errcode='22023';
   end if;
  elsif p_reason is not null or p_severity is not null then
   raise exception 'Commande invalide' using errcode='22023';
  end if;
 end if;
 if p_action='create' then
  insert into schoolnet_private.s6b_incidents(id,school_id,school_year_id,class_id,student_assignment_id,student_id,author_id,occurred_on,body)
  values(p_id,sc.school_id,sc.school_year_id,sc.class_id,sc.student_assignment_id,sc.student_id,auth.uid(),p_occurred_on,btrim(p_body))
  on conflict(id) do nothing returning * into i;
  if not found then
   select * into i from schoolnet_private.s6b_incidents a
   where a.id=p_id and a.author_id=auth.uid() and a.student_assignment_id=p_assignment_id
     and (a.school_id,a.school_year_id,a.class_id,a.student_id)=(sc.school_id,sc.school_year_id,sc.class_id,sc.student_id);
   if not found or not exists(select 1 from schoolnet_private.s6b_incident_events e
      where e.incident_id=p_id and e.row_version=1 and e.private_snapshot->>'occurred_on'=p_occurred_on::text
        and e.private_snapshot->>'body'=btrim(p_body)) then
    raise exception 'Commande déjà utilisée ou inaccessible' using errcode='42501';
   end if;
   return jsonb_build_object('id',i.id,'state',i.state,'row_version',i.row_version,'replayed',true);
  end if;
 elsif p_action='edit' and i.state in ('draft','returned') then
  update schoolnet_private.s6b_incidents set occurred_on=p_occurred_on,body=btrim(p_body),state='draft',review_reason=null,row_version=row_version+1,updated_at=now()
  where id=p_id returning * into i;
 elsif p_action='submit' and i.state='draft' then
  update schoolnet_private.s6b_incidents set state='submitted',review_reason=null,row_version=row_version+1,updated_at=now()
  where id=p_id returning * into i;
 elsif p_action='return' and i.state='submitted' then
  update schoolnet_private.s6b_incidents set state='returned',review_reason=action_reason,row_version=row_version+1,updated_at=now()
  where id=p_id returning * into i;
 elsif p_action='take_charge' and i.state='submitted' then
  update schoolnet_private.s6b_incidents set state='taken_in_charge',severity=p_severity,responsible_id=auth.uid(),taken_at=now(),review_reason=null,row_version=row_version+1,updated_at=now()
  where id=p_id returning * into i;
 else
  raise exception 'Transition interdite' using errcode='22023';
 end if;
 insert into schoolnet_private.s6b_incident_events(incident_id,row_version,action,actor_id,state_after,reason,private_snapshot)
 values(i.id,i.row_version,p_action,auth.uid(),i.state,action_reason,
  jsonb_build_object('occurred_on',i.occurred_on,'body',i.body,'severity',i.severity,'responsible_id',i.responsible_id));
 return jsonb_build_object('id',i.id,'state',i.state,'row_version',i.row_version,'replayed',false);
end $$;
revoke all on function public.schoolnet_s6b_command(text,uuid,integer,uuid,date,text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6b_command(text,uuid,integer,uuid,date,text,text,text) to authenticated;
