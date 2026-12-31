begin;
set local lock_timeout='5s';
set local statement_timeout='60s';
-- 7.R: allow authorized school administrators to prepare official tariff drafts
-- before financial scope approval. Do not open scopes or touch accounting data.
create function schoolnet_finance_real.s7a_draft_school_allowed(p_school uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select coalesce(schoolnet_private.s6a_actor_role()='school_admin' and exists(
  select 1 from public.schoolnet_school_memberships m
  join public.schoolnet_schools s on s.id=m.school_id and s.status='active'
  where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin'
    and m.status='active' and m.revoked_at is null),false)
$$;
create function schoolnet_finance_real.s7a_draft_allowed(p_school uuid,p_year uuid,p_level bigint)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select schoolnet_finance_real.s7a_draft_school_allowed(p_school) and exists(
  select 1 from public.classes c where c.school_id=p_school and c.school_year_id=p_year
  and c.level_id=p_level and c.learning_context='school')
$$;
create function schoolnet_finance_real.s7a_draft_scope_lock(p_school uuid,p_year uuid,p_level bigint)
returns public.school_years language plpgsql security definer set search_path=pg_catalog as $$
declare y public.school_years%rowtype;
begin
 if not schoolnet_finance_real.s7a_draft_allowed(p_school,p_year,p_level) then raise exception 'Accès refusé' using errcode='42501';end if;
 perform 1 from public.schoolnet_school_memberships m
 join public.schoolnet_schools s on s.id=m.school_id and s.status='active'
 join auth.sessions ss on ss.user_id=m.user_id and ss.id::text=auth.jwt()->>'session_id' and (ss.not_after is null or ss.not_after>now())
 where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null
 for share of m,s,ss;
 if not found or not schoolnet_finance_real.s7a_draft_allowed(p_school,p_year,p_level) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into y from public.school_years where id=p_year and is_current for share;
 if not found then raise exception 'Année scolaire active requise' using errcode='22023';end if;
 perform 1 from public.classes c where c.school_id=p_school and c.school_year_id=p_year and c.level_id=p_level and c.learning_context='school' limit 1 for share of c;
 if not found then raise exception 'Niveau existant requis' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school::text||'/'||p_year::text||'/'||p_level::text,7001));
 return y;
end $$;
revoke all on function schoolnet_finance_real.s7a_draft_school_allowed(uuid),schoolnet_finance_real.s7a_draft_allowed(uuid,uuid,bigint),schoolnet_finance_real.s7a_draft_scope_lock(uuid,uuid,bigint) from public,anon,authenticated,service_role;

-- Tariff-only context; the original financial context remains gated by approved scopes.
create function schoolnet_finance_real_rpc.schoolnet_s7a_tariff_context()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 if schoolnet_private.s6a_actor_role() is distinct from 'school_admin' then raise exception 'Accès refusé' using errcode='42501';end if;
 return (
  with mine as (
   select s.id,s.name,s.code from public.schoolnet_schools s
   where schoolnet_finance_real.s7a_draft_school_allowed(s.id)
  ), tuples as (
   select distinct c.school_id,c.school_year_id,c.level_id from public.classes c
   join mine m on m.id=c.school_id join public.school_years y on y.id=c.school_year_id
   join public.levels l on l.id=c.level_id where c.learning_context='school'
  )
  select jsonb_build_object('mode','REAL',
   'schools',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'name',m.name,'code',m.code) order by m.name,m.id) from mine m),'[]'),
   'years',coalesce((select jsonb_agg(jsonb_build_object('id',y.id,'name',y.name,'starts_on',y.starts_on,'ends_on',y.ends_on,'is_current',y.is_current) order by y.starts_on desc,y.id) from public.school_years y where exists(select 1 from mine)),'[]'),
   'levels',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'name',l.name) order by l.order_index,l.id) from public.levels l where exists(select 1 from tuples t where t.level_id=l.id)),'[]'),
   'scopes',coalesce((select jsonb_agg(jsonb_build_object('school',t.school_id,'year',t.school_year_id,'level',t.level_id,'open',schoolnet_finance_real.s7a_allowed(t.school_id,t.school_year_id)) order by t.school_id,t.school_year_id,t.level_id) from tuples t),'[]')
  )
 );
end $$;
revoke all on function schoolnet_finance_real_rpc.schoolnet_s7a_tariff_context() from public,anon,authenticated,service_role;
grant execute on function schoolnet_finance_real_rpc.schoolnet_s7a_tariff_context() to authenticated;
create function public.schoolnet_real_s7a_tariff_context() returns jsonb language sql stable security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7a_tariff_context() $$;
revoke all on function public.schoolnet_real_s7a_tariff_context() from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7a_tariff_context() to authenticated;

create or replace function schoolnet_finance_real_rpc.schoolnet_s7a_list(p_school uuid,p_year uuid,p_level bigint,p_limit integer default 30,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare opened boolean:=schoolnet_finance_real.s7a_allowed(p_school,p_year);
begin
 if not opened and not schoolnet_finance_real.s7a_draft_allowed(p_school,p_year,p_level) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_year is null or p_level is null or p_limit not between 1 and 100 or p_offset not between 0 and 100000 or p_limit is null or p_offset is null then raise exception 'Filtres invalides' using errcode='22023';end if;
 return jsonb_build_object('total',(select count(*) from schoolnet_finance_real.s7a_tariffs t where (t.school_id,t.school_year_id,t.level_id)=(p_school,p_year,p_level) and (opened or t.state in('draft','discarded'))),
 'rows',coalesce((select jsonb_agg(schoolnet_finance_real.s7a_snapshot(x.id)-'items' order by x.version_number desc) from (select id,version_number from schoolnet_finance_real.s7a_tariffs t where (t.school_id,t.school_year_id,t.level_id)=(p_school,p_year,p_level) and (opened or t.state in('draft','discarded')) order by t.version_number desc limit p_limit offset p_offset) x),'[]'));
end $$;
create or replace function schoolnet_finance_real_rpc.schoolnet_s7a_get(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare t schoolnet_finance_real.s7a_tariffs%rowtype;
begin
 select * into t from schoolnet_finance_real.s7a_tariffs where id=p_id;
 if not found or (not schoolnet_finance_real.s7a_allowed(t.school_id,t.school_year_id) and not (t.state in('draft','discarded') and schoolnet_finance_real.s7a_draft_allowed(t.school_id,t.school_year_id,t.level_id))) then raise exception 'Accès refusé' using errcode='42501';end if;
 return jsonb_build_object('tariff',schoolnet_finance_real.s7a_snapshot(p_id),
 'events',coalesce((select jsonb_agg(to_jsonb(x) order by x.revision desc) from (select revision,action,reason,actor_id,occurred_at from schoolnet_finance_real.s7a_tariff_events where tariff_id=p_id order by revision desc limit 20) x),'[]'));
end $$;
create or replace function schoolnet_finance_real_rpc.schoolnet_s7a_command(p_school uuid,p_year uuid,p_level bigint,p_id uuid,p_operation uuid,p_action text,p_expected_revision integer,p_items jsonb,p_reason text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare y public.school_years%rowtype; t schoolnet_finance_real.s7a_tariffs%rowtype; prior schoolnet_finance_real.s7a_tariffs%rowtype; ev schoolnet_finance_real.s7a_tariff_events%rowtype; canon jsonb; req jsonb; reason text:=btrim(p_reason); next_version integer;
begin
 if p_action in('create','edit','discard') then
  y:=schoolnet_finance_real.s7a_draft_scope_lock(p_school,p_year,p_level);
 else
  -- Activation (including retries) always uses the original approved-scope lock.
  perform schoolnet_finance_real.require_scope(p_school,p_year);
  y:=schoolnet_finance_real.s7a_scope_lock(p_school,p_year,p_level);
 end if;
 if p_id is null or p_operation is null or p_action is null or p_action not in('create','edit','publish','discard') or p_expected_revision is null or p_expected_revision<0 or reason is null or char_length(reason) not between 3 and 500 then raise exception 'Commande et motif requis' using errcode='22023';end if;
 if p_action in('create','edit') then canon:=schoolnet_finance_real.s7a_normalize(p_items,y.starts_on,y.ends_on);
 elsif p_items is not null then raise exception 'Les versions publiées ne sont pas modifiables' using errcode='22023';end if;
 select * into t from schoolnet_finance_real.s7a_tariffs where id=p_id for update;
 if found and (t.school_id,t.school_year_id,t.level_id) is distinct from (p_school,p_year,p_level) then raise exception 'Accès refusé' using errcode='42501';end if;
 req:=jsonb_build_object('action',p_action,'expected_revision',p_expected_revision,'items',canon,'reason',reason);
 select * into ev from schoolnet_finance_real.s7a_tariff_events where tariff_id=p_id and operation_id=p_operation;
 if found then
  if ev.actor_id<>auth.uid() or ev.request is distinct from req then raise exception 'Opération déjà utilisée' using errcode='PT409';end if;
  return ev.snapshot;
 end if;
 if p_action='create' then
  if t.id is not null or p_expected_revision<>0 or exists(select 1 from schoolnet_finance_real.s7a_tariffs where (school_id,school_year_id,level_id)=(p_school,p_year,p_level) and state='draft') then raise exception 'Un brouillon existe déjà ou identifiant non disponible' using errcode='PT409';end if;
  select coalesce(max(version_number),0)+1 into next_version from schoolnet_finance_real.s7a_tariffs where (school_id,school_year_id,level_id)=(p_school,p_year,p_level);
  insert into schoolnet_finance_real.s7a_tariffs(id,school_id,school_year_id,level_id,version_number,revision,state,items,created_by,updated_by)
  values(p_id,p_school,p_year,p_level,next_version,1,'draft',canon,auth.uid(),auth.uid());
 else
  if t.id is null then raise exception 'Accès refusé' using errcode='42501';end if;
  if t.state<>'draft' or t.revision<>p_expected_revision then raise exception 'Version figée ou modifiée, actualisez' using errcode='PT409';end if;
  if p_action='publish' then
   select * into prior from schoolnet_finance_real.s7a_tariffs where (school_id,school_year_id,level_id)=(p_school,p_year,p_level) and state='active' for update;
   if found then
     update schoolnet_finance_real.s7a_tariffs set state='superseded',closed_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid(),revision=revision+1 where id=prior.id;
     -- An internally generated event ID avoids collision with user operation IDs in the old version.
     perform schoolnet_finance_real.s7a_record(prior.id,gen_random_uuid(),'supersede','Remplacé par la version '||t.version_number,jsonb_build_object('superseded_by',p_id,'publish_operation',p_operation));
   end if;
   update schoolnet_finance_real.s7a_tariffs set state='active',published_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid(),revision=revision+1 where id=p_id;
  elsif p_action='discard' then
   update schoolnet_finance_real.s7a_tariffs set state='discarded',closed_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid(),revision=revision+1 where id=p_id;
  else
   update schoolnet_finance_real.s7a_tariffs set items=canon,updated_at=clock_timestamp(),updated_by=auth.uid(),revision=revision+1 where id=p_id;
  end if;
 end if;
 return schoolnet_finance_real.s7a_record(p_id,p_operation,p_action,reason,req);
end $$;
commit;
