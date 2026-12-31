begin;
set local lock_timeout='5s';
set local statement_timeout='60s';
-- Local autonomy. No automatic opening, catalogue, financial transaction or sanction.
-- Financial scope: only an authenticated responsible may open its school/year by
-- publishing an existing official draft, with documented, explicit approval.
create function schoolnet_finance_real_rpc.schoolnet_s7a_local_publish(
 p_school uuid,p_year uuid,p_level bigint,p_id uuid,p_operation uuid,p_expected_revision integer,
 p_reference text,p_signer_title text,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare approval text:=btrim(p_reference); signer text:=btrim(p_signer_title); g schoolnet_finance_real.scopes%rowtype;
begin
 if not schoolnet_finance_real.s7a_draft_allowed(p_school,p_year,p_level) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_confirmed is distinct from true or approval is null or char_length(approval) not between 3 and 200 or approval ~ '[[:cntrl:]]'
  or signer is null or char_length(signer) not between 3 and 100 or signer ~ '[[:cntrl:]]'
  or p_id is null or p_operation is null or p_expected_revision is null or p_expected_revision<1 then
  raise exception 'Validation officielle, signataire et confirmation requis' using errcode='22023';end if;
 -- Existing approved scopes keep their original approval; ordinary publishing stays unchanged.
 if schoolnet_finance_real.s7a_allowed(p_school,p_year) then
  return schoolnet_finance_real_rpc.schoolnet_s7a_command(p_school,p_year,p_level,p_id,p_operation,'publish',p_expected_revision,null,approval);
 end if;
 perform schoolnet_finance_real.s7a_draft_scope_lock(p_school,p_year,p_level);
 -- A pre-existing disabled scope denotes a suspension, not an unconfigured scope.
 insert into schoolnet_finance_real.scopes(school_id,school_year_id,enabled,approval_reference,signer_title,approved_by,approved_at)
 values(p_school,p_year,true,approval,signer,auth.uid(),clock_timestamp()) on conflict(school_id,school_year_id) do nothing;
 select * into g from schoolnet_finance_real.scopes where school_id=p_school and school_year_id=p_year for share;
 if not found or not g.enabled then raise exception 'Périmètre suspendu' using errcode='42501';end if;
 -- Same transaction: any error (wrong draft, stale version, invalid scope) rolls back the opening.
 return schoolnet_finance_real_rpc.schoolnet_s7a_command(p_school,p_year,p_level,p_id,p_operation,'publish',p_expected_revision,null,approval);
end $$;
revoke all on function schoolnet_finance_real_rpc.schoolnet_s7a_local_publish(uuid,uuid,bigint,uuid,uuid,integer,text,text,boolean) from public,anon,authenticated,service_role;
grant execute on function schoolnet_finance_real_rpc.schoolnet_s7a_local_publish(uuid,uuid,bigint,uuid,uuid,integer,text,text,boolean) to authenticated;
create function public.schoolnet_real_s7a_local_publish(p_school uuid,p_year uuid,p_level bigint,p_id uuid,p_operation uuid,p_expected_revision integer,p_reference text,p_signer_title text,p_confirmed boolean)
returns jsonb language sql security invoker set search_path=pg_catalog as $$
 select schoolnet_finance_real_rpc.schoolnet_s7a_local_publish(p_school,p_year,p_level,p_id,p_operation,p_expected_revision,p_reference,p_signer_title,p_confirmed)
$$;
revoke all on function public.schoolnet_real_s7a_local_publish(uuid,uuid,bigint,uuid,uuid,integer,text,text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7a_local_publish(uuid,uuid,bigint,uuid,uuid,integer,text,text,boolean) to authenticated;

-- Expose suspension state only inside the administrator’s own authorized tuple.
create or replace function schoolnet_finance_real_rpc.schoolnet_s7a_tariff_context()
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
   'scopes',coalesce((select jsonb_agg(jsonb_build_object('school',t.school_id,'year',t.school_year_id,'level',t.level_id,'open',schoolnet_finance_real.s7a_allowed(t.school_id,t.school_year_id),'suspended',exists(select 1 from schoolnet_finance_real.scopes g where g.school_id=t.school_id and g.school_year_id=t.school_year_id and not g.enabled)) order by t.school_id,t.school_year_id,t.level_id) from tuples t),'[]')
  )
 );
end $$;

-- Discipline: reuse the existing private catalogue, nominative delegation, review
-- and family-authorisation machinery. No direct access to the private schema.
create schema schoolnet_local_management_rpc;
revoke all on schema schoolnet_local_management_rpc from public,anon,authenticated,service_role;
grant usage on schema schoolnet_local_management_rpc to authenticated;

create function schoolnet_private.s6c_local_school_allowed(p_school uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select coalesce(schoolnet_private.s6a_actor_role()='school_admin' and exists(
  select 1 from public.schoolnet_school_memberships m join public.schoolnet_schools s on s.id=m.school_id and s.status='active'
  where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null),false)
$$;
create function schoolnet_private.s6c_local_school_lock(p_school uuid,p_year uuid)
returns void language plpgsql security definer set search_path=pg_catalog as $$
begin
 if not schoolnet_private.s6c_local_school_allowed(p_school) then raise exception 'Accès refusé' using errcode='42501';end if;
 perform 1 from public.schoolnet_school_memberships m join public.schoolnet_schools s on s.id=m.school_id and s.status='active'
 join auth.sessions ss on ss.user_id=m.user_id and ss.id::text=auth.jwt()->>'session_id' and (ss.not_after is null or ss.not_after>now())
 where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null for share of m,s,ss;
 if not found or not schoolnet_private.s6c_local_school_allowed(p_school) then raise exception 'Accès refusé' using errcode='42501';end if;
 perform 1 from public.school_years where id=p_year and is_current for share;
 if not found then raise exception 'Année scolaire active requise' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school::text||'/'||p_year::text,6062));
end $$;
revoke all on function schoolnet_private.s6c_local_school_allowed(uuid),schoolnet_private.s6c_local_school_lock(uuid,uuid) from public,anon,authenticated,service_role;

-- An immutable control log, separate from student disciplinary records. The
-- existing catalogue/decision/appeal/notice tables and guards are unchanged.
create table schoolnet_private.s6c_local_policy_events(
 operation_id uuid primary key,
 policy_id uuid not null references schoolnet_private.s6c_policy_versions(id) on delete restrict,
 actor_id uuid not null references public.profiles(id) on delete restrict,
 action text not null check(action in ('create','approve','revoke','revoke_delegation','grant_review','revoke_review','allow_family','revoke_family')),
 reference text not null check(char_length(btrim(reference)) between 3 and 500),
 request jsonb not null,
 occurred_at timestamptz not null default clock_timestamp()
);
create index s6c_local_policy_events_policy on schoolnet_private.s6c_local_policy_events(policy_id,occurred_at desc);
alter table schoolnet_private.s6c_local_policy_events enable row level security;
revoke all on schoolnet_private.s6c_local_policy_events from public,anon,authenticated,service_role;

create function schoolnet_local_management_rpc.schoolnet_s6c_policy_context(p_school uuid default null,p_year uuid default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
 if schoolnet_private.s6a_actor_role() is distinct from 'school_admin' then raise exception 'Accès refusé' using errcode='42501';end if;
 if (p_school is null)<>(p_year is null) or (p_school is not null and not schoolnet_private.s6c_local_school_allowed(p_school)) then raise exception 'Accès refusé' using errcode='42501';end if;
 select jsonb_build_object(
  'schools',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'code',s.code) order by s.name,s.id) from public.schoolnet_schools s where schoolnet_private.s6c_local_school_allowed(s.id)),'[]'),
  'years',coalesce((select jsonb_agg(jsonb_build_object('id',y.id,'name',y.name,'starts_on',y.starts_on,'ends_on',y.ends_on,'is_current',y.is_current) order by y.starts_on desc,y.id) from public.school_years y where exists(select 1 from public.schoolnet_schools s where schoolnet_private.s6c_local_school_allowed(s.id))),'[]'),
  'school_id',p_school,'year_id',p_year,
  'authorities',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.full_name) order by p.full_name,p.id) from public.profiles p join public.schoolnet_school_memberships m on m.user_id=p.id and m.school_id=p_school and m.member_role='school_admin' and m.status='active' and m.revoked_at is null join auth.users u on u.id=p.id and u.deleted_at is null and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<=now()) where p.role::text='school_admin'),'[]'),
  'policies',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'regulation_ref',p.regulation_ref,'state',p.state,'created_at',p.created_at,'created_by',p.created_by,'approval_ref',p.approval_ref,'approved_by',p.approved_by,'approved_at',p.approved_at,'revocation_ref',p.revocation_ref,
   'measures',(select coalesce(jsonb_agg(to_jsonb(m)-'policy_id' order by m.code),'[]') from schoolnet_private.s6c_policy_measures m where m.policy_id=p.id),
   'delegations',(select coalesce(jsonb_agg((to_jsonb(d)-'policy_id')||jsonb_build_object('current',schoolnet_private.s6c_delegation_current(p.id,d.measure_code,d.authority_id),'authority_name',coalesce(a.full_name,'Autorité indisponible')) order by d.measure_code,d.authority_id),'[]') from schoolnet_private.s6c_policy_delegations d left join public.profiles a on a.id=d.authority_id where d.policy_id=p.id),
   'reviews',(select coalesce(jsonb_agg(to_jsonb(r)-'policy_id' order by r.measure_code,r.authority_id),'[]') from schoolnet_private.s6c_review_delegations r where r.policy_id=p.id),
   'family',(select to_jsonb(f)-'policy_id' from schoolnet_private.s6d_policy_permissions f where f.policy_id=p.id),
   'events',(select coalesce(jsonb_agg(to_jsonb(e) order by e.occurred_at desc),'[]') from (select action,reference,actor_id,occurred_at from schoolnet_private.s6c_local_policy_events where policy_id=p.id order by occurred_at desc limit 20) e)
   ) order by (p.state='active') desc,p.created_at desc) from (select * from schoolnet_private.s6c_policy_versions v where v.school_id=p_school and v.school_year_id=p_year order by (v.state='active') desc,v.created_at desc limit 50) p),'[]')
 ) into result;
 return result;
end $$;
revoke all on function schoolnet_local_management_rpc.schoolnet_s6c_policy_context(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function schoolnet_local_management_rpc.schoolnet_s6c_policy_context(uuid,uuid) to authenticated;

create function schoolnet_local_management_rpc.schoolnet_s6c_policy_command(
 p_school uuid,p_year uuid,p_policy uuid,p_operation uuid,p_action text,p_reference text,p_confirmed boolean,
 p_measures jsonb default null,p_delegations jsonb default null,p_measure text default null,p_authority uuid default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare p schoolnet_private.s6c_policy_versions%rowtype; e schoolnet_private.s6c_local_policy_events%rowtype;
 ref text:=btrim(p_reference); req jsonb; result_state text;
begin
 perform schoolnet_private.s6c_local_school_lock(p_school,p_year);
 if p_policy is null or p_operation is null or p_action is null
  or p_action not in ('create','approve','revoke','revoke_delegation','grant_review','revoke_review','allow_family','revoke_family')
  or p_confirmed is distinct from true or ref is null or char_length(ref) not between 3 and 500 or ref ~ '[[:cntrl:]]' then raise exception 'Confirmation et référence officielle requises' using errcode='22023';end if;
 req:=jsonb_build_object('school',p_school,'year',p_year,'action',p_action,'reference',ref,'measures',p_measures,'delegations',p_delegations,'measure',p_measure,'authority',p_authority);
 select * into e from schoolnet_private.s6c_local_policy_events where operation_id=p_operation;
 if found then
  if e.actor_id is distinct from auth.uid() or e.policy_id is distinct from p_policy or e.request is distinct from req then raise exception 'Opération incompatible' using errcode='PT409';end if;
  return jsonb_build_object('policy_id',p_policy,'action',p_action,'replayed',true);
 end if;
 if p_action='create' then
  if p_measure is not null or p_authority is not null or jsonb_typeof(p_measures) is distinct from 'array' or jsonb_typeof(p_delegations) is distinct from 'array' or octet_length(req::text)>150000 then raise exception 'Catalogue invalide' using errcode='22023';end if;
  -- No fictitious default: each entered measure must have a named authority.
  if exists(select 1 from jsonb_array_elements(p_measures) m where not exists(select 1 from jsonb_array_elements(p_delegations) d where d->>'measure_code'=m->>'code')) then raise exception 'Autorité nominative requise pour chaque mesure' using errcode='22023';end if;
  perform schoolnet_private.s6c_catalog_draft(p_policy,p_school,p_year,ref,p_measures,p_delegations);
  update schoolnet_private.s6c_policy_versions set created_by=auth.uid()::text where id=p_policy;
 else
  if p_measures is not null or p_delegations is not null then raise exception 'Les versions existantes sont immuables' using errcode='22023';end if;
  select * into p from schoolnet_private.s6c_policy_versions where id=p_policy and school_id=p_school and school_year_id=p_year for update;
  if not found then raise exception 'Accès refusé' using errcode='42501';end if;
  if p_action in ('approve','revoke') then
   if p_measure is not null or p_authority is not null then raise exception 'Paramètres incompatibles' using errcode='22023';end if;
   if p_action='approve' then
    -- Recheck every delegation at approval; roles or membership may have changed.
    if exists(select 1 from schoolnet_private.s6c_policy_delegations d where d.policy_id=p.id and not exists(
     select 1 from public.schoolnet_school_memberships m join public.profiles a on a.id=m.user_id and a.role::text='school_admin'
     join auth.users u on u.id=a.id and u.deleted_at is null and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<=now())
     where m.school_id=p_school and m.user_id=d.authority_id and m.member_role='school_admin' and m.status='active' and m.revoked_at is null))
     then raise exception 'Une autorité du catalogue n’est plus habilitée' using errcode='PT409';end if;
    if not exists(select 1 from schoolnet_private.s6c_policy_measures m where m.policy_id=p.id)
     or exists(select 1 from schoolnet_private.s6c_policy_measures m where m.policy_id=p.id and not exists(select 1 from schoolnet_private.s6c_policy_delegations d where d.policy_id=p.id and d.measure_code=m.code and d.revoked_at is null))
     then raise exception 'Catalogue incomplet' using errcode='PT409';end if;
   end if;
   perform schoolnet_private.s6c_catalog_control(p.id,p_action,ref);
   if p_action='approve' then update schoolnet_private.s6c_policy_versions set approved_by=auth.uid()::text where id=p.id;
   else update schoolnet_private.s6c_policy_versions set revoked_by=auth.uid()::text where id=p.id;end if;
  elsif p_action='revoke_delegation' then
   perform schoolnet_private.s6c_catalog_control(p.id,'revoke_delegation',ref,p_measure,p_authority);
   update schoolnet_private.s6c_policy_delegations set revoked_by=auth.uid()::text where policy_id=p.id and measure_code=p_measure and authority_id=p_authority;
  elsif p_action in ('grant_review','revoke_review') then
   if p.state<>'active' then raise exception 'Règlement non actif' using errcode='PT409';end if;
   perform schoolnet_private.s6c_review_control(p.id,p_measure,p_authority,case when p_action='grant_review' then 'grant' else 'revoke' end,ref);
   if p_action='grant_review' then update schoolnet_private.s6c_review_delegations set granted_by=auth.uid()::text where policy_id=p.id and measure_code=p_measure and authority_id=p_authority;
   else update schoolnet_private.s6c_review_delegations set revoked_by=auth.uid()::text where policy_id=p.id and measure_code=p_measure and authority_id=p_authority;end if;
  else
   if p_measure is not null or p_authority is not null or p.state<>'active' then raise exception 'Règlement actif requis' using errcode='PT409';end if;
   if p_action='allow_family' then
    -- Explicit local enablement only; no student notice or message is generated.
    insert into schoolnet_private.s6d_policy_permissions(policy_id,approval_ref,approved_by) values(p.id,ref,auth.uid()::text)
     on conflict(policy_id) do nothing;
    if not found then raise exception 'Autorisation déjà enregistrée ; nouvelle version requise après retrait' using errcode='PT409';end if;
   else
    update schoolnet_private.s6d_policy_permissions set revoked_at=clock_timestamp(),revocation_ref=ref where policy_id=p.id and revoked_at is null;
    if not found then raise exception 'Autorisation indisponible' using errcode='PT409';end if;
   end if;
  end if;
 end if;
 insert into schoolnet_private.s6c_local_policy_events(operation_id,policy_id,actor_id,action,reference,request)
 values(p_operation,p_policy,auth.uid(),p_action,ref,req);
 select state into result_state from schoolnet_private.s6c_policy_versions where id=p_policy;
 return jsonb_build_object('policy_id',p_policy,'action',p_action,'state',result_state,'replayed',false);
end $$;
revoke all on function schoolnet_local_management_rpc.schoolnet_s6c_policy_command(uuid,uuid,uuid,uuid,text,text,boolean,jsonb,jsonb,text,uuid) from public,anon,authenticated,service_role;
grant execute on function schoolnet_local_management_rpc.schoolnet_s6c_policy_command(uuid,uuid,uuid,uuid,text,text,boolean,jsonb,jsonb,text,uuid) to authenticated;
create function public.schoolnet_s6c_policy_context(p_school uuid default null,p_year uuid default null)
returns jsonb language sql stable security invoker set search_path=pg_catalog as $$ select schoolnet_local_management_rpc.schoolnet_s6c_policy_context(p_school,p_year) $$;
create function public.schoolnet_s6c_policy_command(p_school uuid,p_year uuid,p_policy uuid,p_operation uuid,p_action text,p_reference text,p_confirmed boolean,p_measures jsonb default null,p_delegations jsonb default null,p_measure text default null,p_authority uuid default null)
returns jsonb language sql security invoker set search_path=pg_catalog as $$ select schoolnet_local_management_rpc.schoolnet_s6c_policy_command(p_school,p_year,p_policy,p_operation,p_action,p_reference,p_confirmed,p_measures,p_delegations,p_measure,p_authority) $$;
revoke all on function public.schoolnet_s6c_policy_context(uuid,uuid),public.schoolnet_s6c_policy_command(uuid,uuid,uuid,uuid,text,text,boolean,jsonb,jsonb,text,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6c_policy_context(uuid,uuid),public.schoolnet_s6c_policy_command(uuid,uuid,uuid,uuid,text,text,boolean,jsonb,jsonb,text,uuid) to authenticated;
commit;
