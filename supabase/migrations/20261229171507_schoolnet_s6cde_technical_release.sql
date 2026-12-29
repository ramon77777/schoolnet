-- SCHOOLNET V9 — 6.C / 6.D / 6.E — technical release, policy and communication not activated.
-- No seed, no R2.5, no enrollment mutation. Source: the five previously qualified sandbox migrations.
do $preflight$ begin
 if exists(select 1 from public.notifications where event_key like 'schoolnet_s6d:%' or action_url='/app/parent/school-information') then raise exception 'A notification already uses the reserved 6.D namespace'; end if;
end $preflight$;

-- Source: s6c_instruction_CANDIDATE_ONLY.sql
-- SCHOOLNET 6.C.1 — SANDBOX ONLY. No decision, sanction, contestation, family publication
-- or notification. No alteration of 6.A, 6.B, Storage, inscriptions or R2.5.
-- Reuse the live-session, affiliation, assignment and responsible-only 6.B evidence fence.
create table schoolnet_private.s6c_instructions (
 incident_id uuid primary key references schoolnet_private.s6b_incidents(id) on delete restrict,
 opened_by uuid not null references public.profiles(id) on delete restrict,
 state text not null default 'collecting' check(state in ('collecting','ready_for_review')),
 row_version integer not null default 1 check(row_version>0),
 opened_at timestamptz not null default clock_timestamp(),
 updated_at timestamptz not null default clock_timestamp()
);
create table schoolnet_private.s6c_instruction_events (
 incident_id uuid not null references schoolnet_private.s6c_instructions(incident_id) on delete restrict,
 row_version integer not null check(row_version>0),
 operation_id uuid not null,
 actor_id uuid not null references public.profiles(id) on delete restrict,
 action text not null check(action in ('open','add_element','correct_element','mark_ready','resume')),
 occurred_at timestamptz not null default clock_timestamp(),
 state_after text not null check(state_after in ('collecting','ready_for_review')),
 element_kind text check(element_kind in ('account','fact_check','document_review','other')),
 source_label text check(source_label is null or char_length(btrim(source_label)) between 3 and 200),
 collected_on date,
 body text check(body is null or char_length(btrim(body)) between 3 and 3000),
 evidence_id uuid references schoolnet_private.s6b_incident_evidence(id) on delete restrict,
 supersedes_version integer,
 reason text check(reason is null or char_length(btrim(reason)) between 3 and 500),
 primary key(incident_id,row_version),
 unique(incident_id,operation_id),
 foreign key(incident_id,supersedes_version) references schoolnet_private.s6c_instruction_events(incident_id,row_version) on delete restrict,
 check(supersedes_version is null or supersedes_version<row_version),
 check((action in ('add_element','correct_element') and element_kind is not null and source_label is not null and collected_on is not null and body is not null)
    or (action not in ('add_element','correct_element') and element_kind is null and source_label is null and collected_on is null and body is null and evidence_id is null)),
 check((action='correct_element')=(supersedes_version is not null)),
 check((action in ('correct_element','resume'))=(reason is not null)),
 check((action='mark_ready')=(state_after='ready_for_review'))
);
create unique index s6c_event_single_correction_idx on schoolnet_private.s6c_instruction_events(incident_id,supersedes_version) where supersedes_version is not null;
create index s6c_instruction_event_evidence_idx on schoolnet_private.s6c_instruction_events(evidence_id) where evidence_id is not null;
alter table schoolnet_private.s6c_instructions enable row level security;
alter table schoolnet_private.s6c_instruction_events enable row level security;
revoke all on schoolnet_private.s6c_instructions,schoolnet_private.s6c_instruction_events from public,anon,authenticated,service_role;

-- One authorized read path for the case header and paginated immutable journal.
-- No new global search, list of students, Storage URL, disclosure or duplicated incident fact.
create function public.schoolnet_s6c_get(p_incident_id uuid,p_limit integer default 50,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare i schoolnet_private.s6c_instructions%rowtype; j jsonb;
begin
 if not schoolnet_private.s6b_evidence_allowed(p_incident_id) then raise exception 'Accès refusé' using errcode='42501'; end if;
 if p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset<0 or p_offset>10000 then
  raise exception 'Pagination invalide' using errcode='22023';
 end if;
 select * into i from schoolnet_private.s6c_instructions where incident_id=p_incident_id;
 if not found then return jsonb_build_object('instruction',null,'events','[]'::jsonb,'total',0); end if;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.version desc),'[]'::jsonb) into j from (
  select v.row_version as version,v.action,v.actor_id as recorded_by,v.occurred_at as at,v.state_after,v.element_kind,v.source_label,v.collected_on,v.body,
   v.evidence_id,case when b.state='ready' then 'ready' when b.state='withdrawn' then 'withdrawn' else null end evidence_state,
   v.supersedes_version,v.reason,exists(select 1 from schoolnet_private.s6c_instruction_events x where x.incident_id=v.incident_id and x.supersedes_version=v.row_version) as superseded
  from schoolnet_private.s6c_instruction_events v
  left join schoolnet_private.s6b_incident_evidence b on b.id=v.evidence_id and b.incident_id=v.incident_id
  where v.incident_id=p_incident_id order by v.row_version desc limit p_limit offset p_offset
 ) e;
 return jsonb_build_object('instruction',jsonb_build_object('incident_id',i.incident_id,'state',i.state,'row_version',i.row_version,
  'opened_at',i.opened_at,'updated_at',i.updated_at),'events',j,'total',i.row_version);
end $$;
revoke all on function public.schoolnet_s6c_get(uuid,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6c_get(uuid,integer,integer) to authenticated;

-- Explicit commands only. All case changes, including retries, require live scope + lock.
-- An element is a sourced note, not a verified fact or a recommendation. Corrections append,
-- never overwrite. "ready_for_review" is merely a private preparation status, not a decision.
create function public.schoolnet_s6c_command(
 p_incident_id uuid,p_action text,p_operation_id uuid,p_expected_version integer,
 p_element_kind text default null,p_source_label text default null,p_collected_on date default null,
 p_body text default null,p_evidence_id uuid default null,p_supersedes_version integer default null,p_reason text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare i schoolnet_private.s6c_instructions%rowtype; e schoolnet_private.s6c_instruction_events%rowtype;
 next_state text:='collecting'; opened boolean; source_text text:=btrim(p_source_label,E' \t\r\n'); body_text text:=btrim(p_body,E' \t\r\n'); reason_text text:=btrim(p_reason,E' \t\r\n');
begin
 perform schoolnet_private.s6b_evidence_lock(p_incident_id);
 if p_action is null or p_action not in ('open','add_element','correct_element','mark_ready','resume')
  or p_operation_id is null or p_expected_version is null or p_expected_version<0 then
   raise exception 'Commande invalide' using errcode='22023'; end if;
 if p_action in ('add_element','correct_element') then
  if p_element_kind is null or p_element_kind not in ('account','fact_check','document_review','other')
   or source_text is null or char_length(source_text) not between 3 and 200 or source_text ~ '[[:cntrl:]]'
   or p_collected_on is null or p_collected_on>current_date
   or p_collected_on<(select occurred_on from schoolnet_private.s6b_incidents where id=p_incident_id)
   or body_text is null or char_length(body_text) not between 3 and 3000 then
   raise exception 'Élément invalide' using errcode='22023'; end if;
 elsif p_element_kind is not null or p_source_label is not null or p_collected_on is not null or p_body is not null or p_evidence_id is not null then
   raise exception 'Commande invalide' using errcode='22023'; end if;
 if p_action='correct_element' then
  if p_supersedes_version is null or p_supersedes_version<2 then raise exception 'Élément à corriger requis' using errcode='22023'; end if;
 elsif p_supersedes_version is not null then raise exception 'Commande invalide' using errcode='22023'; end if;
 if p_action in ('correct_element','resume') then
  if reason_text is null or char_length(reason_text) not between 3 and 500 then raise exception 'Motif requis' using errcode='22023'; end if;
 elsif p_reason is not null then raise exception 'Commande invalide' using errcode='22023'; end if;

 select * into i from schoolnet_private.s6c_instructions where incident_id=p_incident_id for update;
 opened:=found;
 if opened then
  select * into e from schoolnet_private.s6c_instruction_events where incident_id=p_incident_id and operation_id=p_operation_id;
  if found then
   if (e.actor_id,e.action,e.row_version-1,e.element_kind,e.source_label,e.collected_on,e.body,e.evidence_id,e.supersedes_version,e.reason)
    is distinct from (auth.uid(),p_action,p_expected_version,p_element_kind,source_text,p_collected_on,body_text,p_evidence_id,p_supersedes_version,reason_text)
    then raise exception 'Opération incompatible' using errcode='PT409'; end if;
   return jsonb_build_object('incident_id',i.incident_id,'state',i.state,'row_version',i.row_version,'event_version',e.row_version,'replayed',true);
  end if;
 end if;
 if p_action='open' then
  if opened or p_expected_version<>0 then raise exception 'Version obsolète, actualisez' using errcode='PT409'; end if;
  insert into schoolnet_private.s6c_instructions(incident_id,opened_by) values(p_incident_id,auth.uid()) returning * into i;
 else
  if not opened or i.row_version<>p_expected_version then raise exception 'Version obsolète, actualisez' using errcode='PT409'; end if;
  if i.row_version>=10000 then raise exception 'Limite de préparation atteinte' using errcode='PT409'; end if;
  if p_action in ('add_element','correct_element','mark_ready') and i.state<>'collecting'
     or p_action='resume' and i.state<>'ready_for_review' then raise exception 'Transition interdite' using errcode='22023';end if;
  if p_evidence_id is not null and not exists(select 1 from schoolnet_private.s6b_incident_evidence
      where id=p_evidence_id and incident_id=p_incident_id and state='ready') then
   raise exception 'Pièce indisponible' using errcode='PT409';end if;
  if p_action='correct_element' and (
      not exists(select 1 from schoolnet_private.s6c_instruction_events where incident_id=p_incident_id and row_version=p_supersedes_version and action in ('add_element','correct_element'))
      or exists(select 1 from schoolnet_private.s6c_instruction_events where incident_id=p_incident_id and supersedes_version=p_supersedes_version))
   then raise exception 'Élément déjà corrigé ou indisponible' using errcode='PT409';end if;
  if p_action='mark_ready' then
   if not exists(select 1 from schoolnet_private.s6c_instruction_events where incident_id=p_incident_id and action in ('add_element','correct_element')) then
    raise exception 'Recueillez au moins un élément' using errcode='22023';end if;
   next_state:='ready_for_review';
  end if;
  update schoolnet_private.s6c_instructions set state=next_state,row_version=row_version+1,updated_at=clock_timestamp()
   where incident_id=p_incident_id returning * into i;
 end if;
 insert into schoolnet_private.s6c_instruction_events(incident_id,row_version,operation_id,actor_id,action,state_after,
  element_kind,source_label,collected_on,body,evidence_id,supersedes_version,reason)
 values(i.incident_id,i.row_version,p_operation_id,auth.uid(),p_action,i.state,
  p_element_kind,source_text,p_collected_on,body_text,p_evidence_id,p_supersedes_version,reason_text);
 return jsonb_build_object('incident_id',i.incident_id,'state',i.state,'row_version',i.row_version,'event_version',i.row_version,'replayed',false);
end $$;
revoke all on function public.schoolnet_s6c_command(uuid,text,uuid,integer,text,text,date,text,uuid,integer,text) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6c_command(uuid,text,uuid,integer,text,text,date,text,uuid,integer,text) to authenticated;


-- Source: s6c_decisions_CANDIDATE_ONLY.sql
-- SCHOOLNET 6.C.2 — sandbox candidate only. No live disciplinary policy is seeded.
-- Explicit configuration by the controlled DB operator after documented external approval.
-- No direct application grants; no sanction execution, 6.D, R2.5 or inscription writes.
create table schoolnet_private.s6c_policy_versions (
 id uuid primary key,
 school_id uuid not null references public.schoolnet_schools(id) on delete restrict,
 school_year_id uuid not null references public.school_years(id) on delete restrict,
 regulation_ref text not null check(char_length(btrim(regulation_ref)) between 3 and 500),
 state text not null default 'draft' check(state in ('draft','active','revoked')),
 created_at timestamptz not null default clock_timestamp(),
 created_by text not null default session_user,
 approval_ref text check(approval_ref is null or char_length(btrim(approval_ref)) between 3 and 500),
 approved_at timestamptz, approved_by text,
 revoked_at timestamptz, revoked_by text, revocation_ref text,
 check ((state='draft' and approval_ref is null and approved_at is null and approved_by is null)
     or (state in ('active','revoked') and approval_ref is not null and approved_at is not null and approved_by is not null)),
 check ((state='revoked')=(revoked_at is not null and revoked_by is not null and revocation_ref is not null))
);
create unique index s6c_policy_one_active on schoolnet_private.s6c_policy_versions(school_id,school_year_id) where state='active';
create table schoolnet_private.s6c_policy_measures (
 policy_id uuid not null references schoolnet_private.s6c_policy_versions(id) on delete restrict,
 code text not null check(code ~ '^[A-Z][A-Z0-9_-]{1,39}$'),
 label text not null check(char_length(btrim(label)) between 3 and 160),
 authority_label text not null check(char_length(btrim(authority_label)) between 3 and 160),
 allow_self_decision boolean not null,
 primary key(policy_id,code)
);
create table schoolnet_private.s6c_policy_delegations (
 policy_id uuid not null,
 measure_code text not null,
 authority_id uuid not null references public.profiles(id) on delete restrict,
 delegation_ref text not null check(char_length(btrim(delegation_ref)) between 3 and 500),
 valid_from date not null, valid_to date not null check(valid_to>=valid_from),
 revoked_at timestamptz, revoked_by text, revocation_ref text,
 primary key(policy_id,measure_code,authority_id),
 foreign key(policy_id,measure_code) references schoolnet_private.s6c_policy_measures(policy_id,code) on delete restrict,
 check((revoked_at is null and revoked_by is null and revocation_ref is null) or (revoked_at is not null and revoked_by is not null and revocation_ref is not null))
);
create table schoolnet_private.s6c_decisions (
 incident_id uuid primary key references schoolnet_private.s6c_instructions(incident_id) on delete restrict,
 policy_id uuid not null,
 measure_code text not null,
 proposer_id uuid not null references public.profiles(id) on delete restrict,
 authority_id uuid not null,
 instruction_version integer not null check(instruction_version>0),
 context_fingerprint text not null,
 proposal_reason text not null check(char_length(btrim(proposal_reason)) between 3 and 3000),
 state text not null check(state in ('proposed','returned','withdrawn','accepted','rejected')),
 row_version integer not null check(row_version>0),
 last_reason text,
 decided_at timestamptz,
 updated_at timestamptz not null default clock_timestamp(),
 foreign key(policy_id,measure_code,authority_id) references schoolnet_private.s6c_policy_delegations(policy_id,measure_code,authority_id) on delete restrict,
 check((state in ('accepted','rejected'))=(decided_at is not null)),
 check((state='proposed' and last_reason is null) or (state<>'proposed' and last_reason is not null))
);
create table schoolnet_private.s6c_decision_events (
 incident_id uuid not null references schoolnet_private.s6c_decisions(incident_id) on delete restrict,
 row_version integer not null check(row_version>0),
 operation_id uuid not null,
 actor_id uuid not null references public.profiles(id) on delete restrict,
 action text not null check(action in ('propose','return','withdraw','accept','reject')),
 request jsonb not null,
 snapshot jsonb not null,
 occurred_at timestamptz not null default clock_timestamp(),
 primary key(incident_id,row_version), unique(incident_id,operation_id)
);
alter table schoolnet_private.s6c_policy_versions enable row level security;
alter table schoolnet_private.s6c_policy_measures enable row level security;
alter table schoolnet_private.s6c_policy_delegations enable row level security;
alter table schoolnet_private.s6c_decisions enable row level security;
alter table schoolnet_private.s6c_decision_events enable row level security;
revoke all on schoolnet_private.s6c_policy_versions,schoolnet_private.s6c_policy_measures,schoolnet_private.s6c_policy_delegations,schoolnet_private.s6c_decisions,schoolnet_private.s6c_decision_events from public,anon,authenticated,service_role;

-- No user, even a platform admin or a local manager, can activate or self-grant from the app.
-- The controlled DB operator imports a version after the school supplies the regulation.
-- Approval is a separate operation requiring a genuine external validation reference.
create function schoolnet_private.s6c_catalog_draft(p_id uuid,p_school uuid,p_year uuid,p_regulation text,p_measures jsonb,p_delegations jsonb)
returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare y public.school_years%rowtype; m record; d record;
begin
 if p_id is null or p_regulation is null or char_length(btrim(p_regulation)) not between 3 and 500
  or jsonb_typeof(p_measures) is distinct from 'array' or jsonb_typeof(p_delegations) is distinct from 'array' then raise exception 'Catalogue invalide' using errcode='22023';end if;
 if jsonb_array_length(p_measures) not between 1 and 100 or jsonb_array_length(p_delegations)>500 then raise exception 'Catalogue invalide' using errcode='22023';end if;
 select * into y from public.school_years where id=p_year and is_current;
 if not found or not exists(select 1 from public.schoolnet_schools where id=p_school and status='active') then raise exception 'Périmètre invalide' using errcode='22023';end if;
 insert into schoolnet_private.s6c_policy_versions(id,school_id,school_year_id,regulation_ref) values(p_id,p_school,p_year,btrim(p_regulation));
 for m in select * from jsonb_to_recordset(p_measures) as x(code text,label text,authority_label text,allow_self_decision boolean) loop
  if m.code is null or m.code !~ '^[A-Z][A-Z0-9_-]{1,39}$' or m.label is null or char_length(btrim(m.label)) not between 3 and 160
   or m.authority_label is null or char_length(btrim(m.authority_label)) not between 3 and 160 or m.allow_self_decision is null then raise exception 'Mesure invalide' using errcode='22023';end if;
  insert into schoolnet_private.s6c_policy_measures values(p_id,m.code,btrim(m.label),btrim(m.authority_label),m.allow_self_decision);
 end loop;
 for d in select * from jsonb_to_recordset(p_delegations) as x(measure_code text,authority_id uuid,delegation_ref text,valid_from date,valid_to date) loop
  if d.delegation_ref is null or char_length(btrim(d.delegation_ref)) not between 3 and 500 or d.valid_from is null or d.valid_to is null
   or d.valid_from<y.starts_on or d.valid_to>y.ends_on or d.valid_from>d.valid_to
   or not exists(select 1 from schoolnet_private.s6c_policy_measures where policy_id=p_id and code=d.measure_code)
   or not exists(select 1 from public.profiles p join public.schoolnet_school_memberships sm on sm.user_id=p.id
      where p.id=d.authority_id and p.role::text='school_admin' and sm.school_id=p_school and sm.member_role='school_admin' and sm.status='active' and sm.revoked_at is null)
   then raise exception 'Délégation invalide' using errcode='22023';end if;
  insert into schoolnet_private.s6c_policy_delegations(policy_id,measure_code,authority_id,delegation_ref,valid_from,valid_to)
    values(p_id,d.measure_code,d.authority_id,btrim(d.delegation_ref),d.valid_from,d.valid_to);
 end loop;
 return p_id;
end $$;
revoke all on function schoolnet_private.s6c_catalog_draft(uuid,uuid,uuid,text,jsonb,jsonb) from public,anon,authenticated,service_role;

create function schoolnet_private.s6c_catalog_control(p_policy uuid,p_action text,p_reference text,p_measure text default null,p_authority uuid default null)
returns void language plpgsql security definer set search_path=pg_catalog as $$
declare p schoolnet_private.s6c_policy_versions%rowtype;
begin
 if p_reference is null or char_length(btrim(p_reference)) not between 3 and 500
  or p_action is null or p_action not in ('approve','revoke','revoke_delegation') then raise exception 'Validation documentée requise' using errcode='22023';end if;
 select * into p from schoolnet_private.s6c_policy_versions where id=p_policy for update;
 if not found then raise exception 'Catalogue indisponible' using errcode='22023';end if;
 if p_action='approve' then
  if p_measure is not null or p_authority is not null or p.state<>'draft' or not exists(select 1 from public.schoolnet_schools s join public.school_years y on y.id=p.school_year_id where s.id=p.school_id and s.status='active' and y.is_current)
   or exists(select 1 from schoolnet_private.s6c_policy_versions v where v.school_id=p.school_id and v.school_year_id=p.school_year_id and v.state='active')
   then raise exception 'Activation incompatible' using errcode='PT409';end if;
  update schoolnet_private.s6c_policy_versions set state='active',approval_ref=btrim(p_reference),approved_at=clock_timestamp(),approved_by=session_user where id=p.id;
 elsif p_action='revoke' then
  if p_measure is not null or p_authority is not null or p.state<>'active' then raise exception 'Transition interdite' using errcode='PT409';end if;
  update schoolnet_private.s6c_policy_versions set state='revoked',revocation_ref=btrim(p_reference),revoked_at=clock_timestamp(),revoked_by=session_user where id=p.id;
 else
  if p.state<>'active' or p_measure is null or p_authority is null then raise exception 'Délégation indisponible' using errcode='PT409';end if;
  update schoolnet_private.s6c_policy_delegations set revoked_at=clock_timestamp(),revoked_by=session_user,revocation_ref=btrim(p_reference)
   where policy_id=p.id and measure_code=p_measure and authority_id=p_authority and revoked_at is null;
  if not found then raise exception 'Délégation indisponible' using errcode='PT409';end if;
 end if;
end $$;
revoke all on function schoolnet_private.s6c_catalog_control(uuid,text,text,text,uuid) from public,anon,authenticated,service_role;

-- Current nominative delegation; no client metadata. Policy revocation, expiration,
-- school affiliation loss, account ban or deletion immediately blocks new actions.
create function schoolnet_private.s6c_delegation_current(p_policy uuid,p_measure text,p_authority uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select exists(select 1 from schoolnet_private.s6c_policy_versions p
 join schoolnet_private.s6c_policy_delegations d on d.policy_id=p.id
 join public.schoolnet_schools s on s.id=p.school_id and s.status='active'
 join public.school_years y on y.id=p.school_year_id and y.is_current
 join public.profiles a on a.id=d.authority_id and a.role::text='school_admin'
 join public.schoolnet_school_memberships m on m.school_id=p.school_id and m.user_id=a.id and m.member_role='school_admin' and m.status='active' and m.revoked_at is null
 join auth.users u on u.id=a.id and u.deleted_at is null and (u.banned_until is null or u.banned_until<=now()) and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 where p.id=p_policy and p.state='active' and d.measure_code=p_measure and d.authority_id=p_authority
 and d.revoked_at is null and current_date between d.valid_from and d.valid_to)
$$;
revoke all on function schoolnet_private.s6c_delegation_current(uuid,text,uuid) from public,anon,authenticated,service_role;
create function schoolnet_private.s6c_delegation_lock(p_policy uuid,p_measure text,p_authority uuid)
returns void language plpgsql security definer set search_path=pg_catalog as $$
begin
 perform 1 from schoolnet_private.s6c_policy_versions p join schoolnet_private.s6c_policy_delegations d on d.policy_id=p.id
 join public.profiles a on a.id=d.authority_id join auth.users u on u.id=a.id
 join public.schoolnet_school_memberships m on m.school_id=p.school_id and m.user_id=a.id and m.member_role='school_admin'
 where p.id=p_policy and d.measure_code=p_measure and d.authority_id=p_authority for share of p,d,a,u,m;
 if not schoolnet_private.s6c_delegation_current(p_policy,p_measure,p_authority) then raise exception 'Délégation indisponible' using errcode='42501';end if;
end $$;
revoke all on function schoolnet_private.s6c_delegation_lock(uuid,text,uuid) from public,anon,authenticated,service_role;

-- No new document access. Fingerprint of registration metadata to fail closed after
-- any evidence addition, finalization or withdrawal since the instruction proposal.
create function schoolnet_private.s6c_context_fingerprint(p_incident uuid)
returns text language sql stable security definer set search_path=pg_catalog as $$
 select md5(coalesce(string_agg(to_jsonb(e)::text,'|' order by e.id),''))
 from schoolnet_private.s6b_incident_evidence e where e.incident_id=p_incident
$$;
revoke all on function schoolnet_private.s6c_context_fingerprint(uuid) from public,anon,authenticated,service_role;

-- Read one case only. Responsible sees catalogue/current history. A named delegate
-- sees CURRENT proposal + existing incident fact, never 6.C.1 private notes or file URLs.
create function public.schoolnet_s6c_decision_get(p_incident_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare i schoolnet_private.s6b_incidents%rowtype; d schoolnet_private.s6c_decisions%rowtype; p schoolnet_private.s6c_policy_versions%rowtype;
 responsible boolean; catalogue jsonb:='[]'::jsonb; events jsonb:='[]'::jsonb; current_case jsonb;
begin
 if schoolnet_private.s6a_actor_role() is distinct from 'school_admin' then raise exception 'Accès refusé' using errcode='42501';end if;
 select a.* into i from schoolnet_private.s6b_incidents a join schoolnet_private.s6b_visible_incidents(null) v on v.incident_id=a.id and v.year_current
 where a.id=p_incident_id and a.state='taken_in_charge';
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 responsible:=i.responsible_id=auth.uid();
 select * into d from schoolnet_private.s6c_decisions where incident_id=i.id;
 if not responsible and (d.incident_id is null or d.authority_id is distinct from auth.uid()
  or d.state not in ('proposed','accepted','rejected') or not schoolnet_private.s6c_delegation_current(d.policy_id,d.measure_code,d.authority_id))
 then raise exception 'Accès refusé' using errcode='42501';end if;
 if responsible then
  select * into p from schoolnet_private.s6c_policy_versions where school_id=i.school_id and school_year_id=i.school_year_id and state='active';
  if found then
   select coalesce(jsonb_agg(jsonb_build_object('code',m.code,'label',m.label,'authority_label',m.authority_label,'allow_self_decision',m.allow_self_decision,
    'delegates',coalesce((select jsonb_agg(jsonb_build_object('authority_id',g.authority_id,'name',a.full_name) order by a.full_name,g.authority_id)
     from schoolnet_private.s6c_policy_delegations g join public.profiles a on a.id=g.authority_id
     where g.policy_id=m.policy_id and g.measure_code=m.code and (m.allow_self_decision or g.authority_id<>auth.uid())
     and schoolnet_private.s6c_delegation_current(g.policy_id,g.measure_code,g.authority_id)),'[]'::jsonb)) order by m.code),'[]'::jsonb)
   into catalogue from schoolnet_private.s6c_policy_measures m where m.policy_id=p.id;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('version',e.row_version,'action',e.action,'at',e.occurred_at,'actor_id',e.actor_id,'snapshot',e.snapshot) order by e.row_version desc),'[]'::jsonb)
   into events from schoolnet_private.s6c_decision_events e where e.incident_id=i.id;
 end if;
 if d.incident_id is not null then
  current_case:=(select jsonb_build_object('incident_id',d.incident_id,'state',d.state,'row_version',d.row_version,'policy_id',d.policy_id,'measure_code',d.measure_code,
  'measure_label',m.label,'authority_label',m.authority_label,'proposer_id',d.proposer_id,'authority_id',d.authority_id,'proposal_reason',d.proposal_reason,'last_reason',d.last_reason,
  'instruction_version',d.instruction_version,'decided_at',d.decided_at,'delegation_active',schoolnet_private.s6c_delegation_current(d.policy_id,d.measure_code,d.authority_id),
  'context_current',exists(select 1 from schoolnet_private.s6c_instructions t where t.incident_id=i.id and t.state='ready_for_review' and t.row_version=d.instruction_version)
    and d.context_fingerprint=schoolnet_private.s6c_context_fingerprint(i.id))
  from schoolnet_private.s6c_policy_measures m where m.policy_id=d.policy_id and m.code=d.measure_code);
 end if;
 return jsonb_build_object('responsible',responsible,'policy_id',p.id,'catalogue',catalogue,'decision',current_case,'events',events,
  'incident',jsonb_build_object('id',i.id,'occurred_on',i.occurred_on,'body',i.body,'severity',i.severity));
end $$;
revoke all on function public.schoolnet_s6c_decision_get(uuid) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6c_decision_get(uuid) to authenticated;

-- Human proposal, request for complement, withdrawal, explicit acceptance/rejection.
-- A named authority is not a new global role. Nothing dispatches, notifies or changes
-- a student's schooling, grade, presence, enrollment or family access.
create function public.schoolnet_s6c_decision_command(p_incident_id uuid,p_action text,p_operation_id uuid,p_expected_version integer,p_reason text,
 p_policy_id uuid default null,p_measure_code text default null,p_authority_id uuid default null,p_instruction_version integer default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare i schoolnet_private.s6b_incidents%rowtype; sc schoolnet_private.s6a_observations%rowtype;
 d schoolnet_private.s6c_decisions%rowtype; t schoolnet_private.s6c_instructions%rowtype; e schoolnet_private.s6c_decision_events%rowtype;
 p schoolnet_private.s6c_policy_versions%rowtype; m schoolnet_private.s6c_policy_measures%rowtype; g schoolnet_private.s6c_policy_delegations%rowtype;
 responsible boolean; req jsonb; reason_text text:=btrim(p_reason,E' \t\r\n'); state_next text; current_ver integer;
begin
 if schoolnet_private.s6a_actor_role() is distinct from 'school_admin' then raise exception 'Accès refusé' using errcode='42501';end if;
 select a.* into i from schoolnet_private.s6b_incidents a
 where a.id=p_incident_id and a.state='taken_in_charge'
 and exists(select 1 from schoolnet_private.s6b_visible_incidents(null) v where v.incident_id=a.id and v.year_current)
 for update;
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 sc:=schoolnet_private.s6a_lock_scope(i.student_assignment_id);
 if (sc.school_id,sc.school_year_id,sc.class_id,sc.student_id) is distinct from (i.school_id,i.school_year_id,i.class_id,i.student_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 responsible:=i.responsible_id=auth.uid();
 select * into d from schoolnet_private.s6c_decisions where incident_id=p_incident_id for update;
 if p_action in ('propose','withdraw') then
  if not responsible then raise exception 'Accès refusé' using errcode='42501';end if;
 elsif p_action in ('accept','reject','return') then
  if d.incident_id is null or d.authority_id is distinct from auth.uid() then raise exception 'Accès refusé' using errcode='42501';end if;
  perform schoolnet_private.s6c_delegation_lock(d.policy_id,d.measure_code,d.authority_id);
 elsif not responsible then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_action is null or p_action not in ('propose','return','withdraw','accept','reject') or p_operation_id is null or p_expected_version is null or p_expected_version<0
   or reason_text is null or char_length(reason_text) not between 3 and 3000 then raise exception 'Commande invalide, motif requis' using errcode='22023';end if;
 if p_action='propose' then
  if p_policy_id is null or p_measure_code is null or p_authority_id is null or p_instruction_version is null then raise exception 'Proposition incomplète' using errcode='22023';end if;
 elsif p_policy_id is not null or p_measure_code is not null or p_authority_id is not null or p_instruction_version is not null then raise exception 'Commande invalide' using errcode='22023';end if;
 req:=jsonb_build_object('action',p_action,'expected_version',p_expected_version,'reason',reason_text,'policy_id',p_policy_id,'measure_code',p_measure_code,'authority_id',p_authority_id,'instruction_version',p_instruction_version);
 if d.incident_id is not null then
  select * into e from schoolnet_private.s6c_decision_events where incident_id=i.id and operation_id=p_operation_id;
  if found then
   if e.actor_id is distinct from auth.uid() or e.request is distinct from req then raise exception 'Opération incompatible' using errcode='PT409';end if;
   return jsonb_build_object('incident_id',i.id,'state',d.state,'row_version',d.row_version,'event_version',e.row_version,'replayed',true);
  end if;
 end if;
 current_ver:=coalesce(d.row_version,0);
 if current_ver<>p_expected_version or current_ver>=100 or (p_action='propose' and current_ver>=99) then raise exception 'Version incompatible, actualisez' using errcode='PT409';end if;
 if p_action='propose' then
  if d.incident_id is not null and d.state not in ('returned','withdrawn') then raise exception 'Transition interdite' using errcode='PT409';end if;
  select * into t from schoolnet_private.s6c_instructions where incident_id=i.id and state='ready_for_review' and row_version=p_instruction_version;
  if not found then raise exception 'Instruction non prête ou obsolète' using errcode='PT409';end if;
  if exists(select 1 from schoolnet_private.s6b_incident_evidence where incident_id=i.id and state='reserved' and expires_at>clock_timestamp()) then raise exception 'Pièce en attente de dépôt' using errcode='PT409';end if;
  select * into p from schoolnet_private.s6c_policy_versions where id=p_policy_id and school_id=i.school_id and school_year_id=i.school_year_id and state='active' for share;
  if not found then raise exception 'Règlement non validé ou indisponible' using errcode='PT409';end if;
  select * into m from schoolnet_private.s6c_policy_measures where policy_id=p.id and code=p_measure_code;
  if not found then raise exception 'Mesure indisponible' using errcode='PT409';end if;
  if not m.allow_self_decision and p_authority_id=auth.uid() then raise exception 'Autorité distincte requise' using errcode='42501';end if;
  perform schoolnet_private.s6c_delegation_lock(p.id,m.code,p_authority_id);
  insert into schoolnet_private.s6c_decisions(incident_id,policy_id,measure_code,proposer_id,authority_id,instruction_version,context_fingerprint,proposal_reason,state,row_version)
   values(i.id,p.id,m.code,auth.uid(),p_authority_id,t.row_version,schoolnet_private.s6c_context_fingerprint(i.id),reason_text,'proposed',current_ver+1)
   on conflict(incident_id) do update set policy_id=excluded.policy_id,measure_code=excluded.measure_code,proposer_id=excluded.proposer_id,
     authority_id=excluded.authority_id,instruction_version=excluded.instruction_version,context_fingerprint=excluded.context_fingerprint,proposal_reason=excluded.proposal_reason,
     state='proposed',row_version=excluded.row_version,last_reason=null,decided_at=null,updated_at=clock_timestamp()
   returning * into d;
 else
  if d.incident_id is null or d.state<>'proposed' then raise exception 'Transition interdite' using errcode='PT409';end if;
  if p_action in ('accept','reject') then
   -- Locking the incident serializes 6.C.1 commands and 6.B evidence mutations.
   if not exists(select 1 from schoolnet_private.s6c_instructions where incident_id=i.id and state='ready_for_review' and row_version=d.instruction_version)
    or d.context_fingerprint<>schoolnet_private.s6c_context_fingerprint(i.id)
    or exists(select 1 from schoolnet_private.s6b_incident_evidence where incident_id=i.id and state='reserved' and expires_at>clock_timestamp()) then raise exception 'Instruction ou pièces modifiées, reprendre la proposition' using errcode='PT409';end if;
   state_next:=case when p_action='accept' then 'accepted' else 'rejected' end;
  else state_next:=case when p_action='return' then 'returned' else 'withdrawn' end;
  end if;
  update schoolnet_private.s6c_decisions set state=state_next,row_version=row_version+1,last_reason=reason_text,updated_at=clock_timestamp(),
   decided_at=case when state_next in ('accepted','rejected') then clock_timestamp() else null end where incident_id=i.id returning * into d;
 end if;
 select * into strict p from schoolnet_private.s6c_policy_versions where id=d.policy_id;
 select * into strict m from schoolnet_private.s6c_policy_measures where policy_id=d.policy_id and code=d.measure_code;
 select * into strict g from schoolnet_private.s6c_policy_delegations where policy_id=d.policy_id and measure_code=d.measure_code and authority_id=d.authority_id;
 insert into schoolnet_private.s6c_decision_events(incident_id,row_version,operation_id,actor_id,action,request,snapshot)
 values(i.id,d.row_version,p_operation_id,auth.uid(),p_action,req,to_jsonb(d)||jsonb_build_object('regulation_ref',p.regulation_ref,'approval_ref',p.approval_ref,
 'measure_label',m.label,'authority_label',m.authority_label,'delegation_ref',g.delegation_ref,'allow_self_decision',m.allow_self_decision));
 return jsonb_build_object('incident_id',i.id,'state',d.state,'row_version',d.row_version,'event_version',d.row_version,'replayed',false);
end $$;
revoke all on function public.schoolnet_s6c_decision_command(uuid,text,uuid,integer,text,uuid,text,uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6c_decision_command(uuid,text,uuid,integer,text,uuid,text,uuid,integer) to authenticated;

-- A recorded decision freezes its instruction from further edits; 6.C.3 will handle
-- contested decisions separately. 6.B evidence withdrawal remains available.
create function schoolnet_private.s6c_freeze_decided_instruction()
returns trigger language plpgsql set search_path=pg_catalog as $$
begin
 if exists(select 1 from schoolnet_private.s6c_decisions where incident_id=old.incident_id and state in ('accepted','rejected')) then
   raise exception 'Instruction associée à une décision enregistrée' using errcode='PT409';
 end if;
 return new;
end $$;
revoke all on function schoolnet_private.s6c_freeze_decided_instruction() from public,anon,authenticated,service_role;
create trigger s6c_freeze_decided_instruction before update on schoolnet_private.s6c_instructions
 for each row execute function schoolnet_private.s6c_freeze_decided_instruction();


-- Source: s6c_appeals_CANDIDATE_ONLY.sql
-- SCHOOLNET V9 6.C.3 — sandbox only. Internal receipt and reasoned review opinion.
-- No assumed statutory deadline, official remedy, sanction execution, family access,
-- changes to a final decision/initial instruction, R2.5 or inscriptions.
create table schoolnet_private.s6c_review_delegations (
 policy_id uuid not null, measure_code text not null, authority_id uuid not null,
 review_ref text not null check(char_length(btrim(review_ref)) between 3 and 500),
 granted_at timestamptz not null default clock_timestamp(), granted_by text not null default session_user,
 revoked_at timestamptz, revoked_by text, revocation_ref text,
 primary key(policy_id,measure_code,authority_id),
 foreign key(policy_id,measure_code,authority_id) references schoolnet_private.s6c_policy_delegations(policy_id,measure_code,authority_id) on delete restrict,
 check((revoked_at is null and revoked_by is null and revocation_ref is null) or (revoked_at is not null and revoked_by is not null and revocation_ref is not null))
);
create table schoolnet_private.s6c_appeals (
 incident_id uuid primary key references schoolnet_private.s6c_decisions(incident_id) on delete restrict,
 decision_version integer not null check(decision_version>0),
 registered_by uuid not null references public.profiles(id) on delete restrict,
 received_on date not null,
 state text not null check(state in ('received','assigned','returned','reviewed')),
 row_version integer not null check(row_version>0),
 registered_at timestamptz not null default clock_timestamp(),
 updated_at timestamptz not null default clock_timestamp(),
 review_policy_id uuid, review_measure_code text, reviewer_id uuid,
 context_fingerprint text,
 review_outcome text check(review_outcome in ('recommend_maintain','recommend_reconsider')),
 reviewed_at timestamptz,
 foreign key(incident_id,decision_version) references schoolnet_private.s6c_decision_events(incident_id,row_version) on delete restrict,
 foreign key(review_policy_id,review_measure_code,reviewer_id) references schoolnet_private.s6c_review_delegations(policy_id,measure_code,authority_id) on delete restrict,
 check((state in ('assigned','reviewed') and review_policy_id is not null and review_measure_code is not null and reviewer_id is not null and context_fingerprint is not null)
 or (state in ('received','returned') and review_policy_id is null and review_measure_code is null and reviewer_id is null and context_fingerprint is null)),
 check((state='reviewed' and review_outcome is not null and reviewed_at is not null) or (state<>'reviewed' and review_outcome is null and reviewed_at is null))
);
create table schoolnet_private.s6c_appeal_events (
 incident_id uuid not null references schoolnet_private.s6c_appeals(incident_id) on delete restrict,
 row_version integer not null check(row_version>0),
 operation_id uuid not null,
 actor_id uuid not null references public.profiles(id) on delete restrict,
 action text not null check(action in ('register','append','assign','return','recall','conclude')),
 request jsonb not null, snapshot jsonb not null,
 evidence_id uuid references schoolnet_private.s6b_incident_evidence(id) on delete restrict,
 occurred_at timestamptz not null default clock_timestamp(),
 primary key(incident_id,row_version),unique(incident_id,operation_id)
);
alter table schoolnet_private.s6c_review_delegations enable row level security;
alter table schoolnet_private.s6c_appeals enable row level security;
alter table schoolnet_private.s6c_appeal_events enable row level security;
revoke all on schoolnet_private.s6c_review_delegations,schoolnet_private.s6c_appeals,schoolnet_private.s6c_appeal_events from public,anon,authenticated,service_role;

-- Explicit review mandate in addition to an existing active measure delegation.
-- Restricted to the controlled DB owner; no self-grant through app. The reference
-- must reflect actual externally validated authority before any real service opening.
create function schoolnet_private.s6c_review_control(p_policy uuid,p_measure text,p_authority uuid,p_action text,p_reference text)
returns void language plpgsql security definer set search_path=pg_catalog as $$
begin
 if p_action is null or p_action not in ('grant','revoke') or p_reference is null or char_length(btrim(p_reference,E' \t\r\n')) not between 3 and 500
  or p_policy is null or p_measure is null or p_authority is null then raise exception 'Mandat documenté requis' using errcode='22023';end if;
 if p_action='grant' then
  perform schoolnet_private.s6c_delegation_lock(p_policy,p_measure,p_authority);
  if exists(select 1 from schoolnet_private.s6c_review_delegations where policy_id=p_policy and measure_code=p_measure and authority_id=p_authority) then
   raise exception 'Mandat déjà enregistré, nouvelle version du catalogue requise' using errcode='PT409';end if;
  insert into schoolnet_private.s6c_review_delegations(policy_id,measure_code,authority_id,review_ref)
   values(p_policy,p_measure,p_authority,btrim(p_reference,E' \t\r\n'));
 else
  update schoolnet_private.s6c_review_delegations set revoked_at=clock_timestamp(),revoked_by=session_user,revocation_ref=btrim(p_reference,E' \t\r\n')
  where policy_id=p_policy and measure_code=p_measure and authority_id=p_authority and revoked_at is null;
  if not found then raise exception 'Mandat indisponible' using errcode='PT409';end if;
 end if;
end $$;
revoke all on function schoolnet_private.s6c_review_control(uuid,text,uuid,text,text) from public,anon,authenticated,service_role;
create function schoolnet_private.s6c_review_current(p_policy uuid,p_measure text,p_authority uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select schoolnet_private.s6c_delegation_current(p_policy,p_measure,p_authority)
 and exists(select 1 from schoolnet_private.s6c_review_delegations where policy_id=p_policy and measure_code=p_measure and authority_id=p_authority and revoked_at is null)
$$;
revoke all on function schoolnet_private.s6c_review_current(uuid,text,uuid) from public,anon,authenticated,service_role;
create function schoolnet_private.s6c_review_lock(p_policy uuid,p_measure text,p_authority uuid)
returns void language plpgsql security definer set search_path=pg_catalog as $$
begin
 perform schoolnet_private.s6c_delegation_lock(p_policy,p_measure,p_authority);
 perform 1 from schoolnet_private.s6c_review_delegations where policy_id=p_policy and measure_code=p_measure and authority_id=p_authority for share;
 if not schoolnet_private.s6c_review_current(p_policy,p_measure,p_authority) then raise exception 'Mandat de réexamen indisponible' using errcode='42501';end if;
end $$;
revoke all on function schoolnet_private.s6c_review_lock(uuid,text,uuid) from public,anon,authenticated,service_role;

-- Responsible can record received objections without an active mandate. A reviewer
-- gets only the explicitly assigned appeal, final decision extract and fact; no
-- broader instruction/evidence permissions or direct file links.
create function public.schoolnet_s6c_appeal_get(p_incident_id uuid,p_limit integer default 50,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare i schoolnet_private.s6b_incidents%rowtype; d schoolnet_private.s6c_decisions%rowtype; a schoolnet_private.s6c_appeals%rowtype;
 responsible boolean; reviewers jsonb:='[]'::jsonb; events jsonb:='[]'::jsonb; header jsonb; original jsonb;
begin
 if schoolnet_private.s6a_actor_role() is distinct from 'school_admin' then raise exception 'Accès refusé' using errcode='42501';end if;
 select b.* into i from schoolnet_private.s6b_incidents b join schoolnet_private.s6b_visible_incidents(null) v on v.incident_id=b.id and v.year_current
 where b.id=p_incident_id and b.state='taken_in_charge';
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 responsible:=i.responsible_id=auth.uid();
 select * into d from schoolnet_private.s6c_decisions where incident_id=i.id and state in ('accepted','rejected');
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into a from schoolnet_private.s6c_appeals where incident_id=i.id;
 if not responsible and (a.incident_id is null or a.reviewer_id is distinct from auth.uid() or a.state not in ('assigned','reviewed')
  or not schoolnet_private.s6c_review_current(a.review_policy_id,a.review_measure_code,a.reviewer_id)) then raise exception 'Accès refusé' using errcode='42501';end if;
 if a.incident_id is not null and a.decision_version<>d.row_version then raise exception 'Version initiale incompatible' using errcode='PT409';end if;
 if p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset<0 then raise exception 'Pagination invalide' using errcode='22023';end if;
 select jsonb_build_object('version',v.row_version,'state',v.snapshot->>'state','measure_label',v.snapshot->>'measure_label','proposal_reason',v.snapshot->>'proposal_reason',
  'decision_reason',v.snapshot->>'last_reason','decided_at',v.snapshot->>'decided_at','authority_id',v.snapshot->>'authority_id','proposer_id',v.snapshot->>'proposer_id')
 into original from schoolnet_private.s6c_decision_events v where v.incident_id=i.id and v.row_version=d.row_version;
 if responsible then
  select coalesce(jsonb_agg(jsonb_build_object('authority_id',r.authority_id,'name',p.full_name) order by p.full_name,r.authority_id),'[]'::jsonb) into reviewers
  from schoolnet_private.s6c_review_delegations r join public.profiles p on p.id=r.authority_id
  where r.policy_id=d.policy_id and r.measure_code=d.measure_code and r.authority_id<>d.authority_id and r.authority_id<>d.proposer_id
   and r.authority_id<>i.responsible_id and schoolnet_private.s6c_review_current(r.policy_id,r.measure_code,r.authority_id);
 end if;
 if a.incident_id is not null then
  header:=jsonb_build_object('incident_id',a.incident_id,'state',a.state,'row_version',a.row_version,'decision_version',a.decision_version,'received_on',a.received_on,
   'registered_at',a.registered_at,'reviewer_id',a.reviewer_id,'review_outcome',a.review_outcome,'reviewed_at',a.reviewed_at,
   'mandate_active',case when a.reviewer_id is not null then schoolnet_private.s6c_review_current(a.review_policy_id,a.review_measure_code,a.reviewer_id) else null end,
   'context_current',case when a.context_fingerprint is not null then a.context_fingerprint=schoolnet_private.s6c_context_fingerprint(i.id) else null end);
  select coalesce(jsonb_agg(to_jsonb(e) order by e.version desc),'[]'::jsonb) into events from (
   select v.row_version as version,v.actor_id,v.action,v.occurred_at as at,
    v.request->>'reason' as reason,v.request->>'received_on' as received_on,v.request->>'source_label' as source_label,v.request->>'source_ref' as source_ref,
    v.snapshot->>'state' as state_after,v.snapshot->>'reviewer_id' as reviewer_id,v.snapshot->>'review_outcome' as review_outcome,
    v.evidence_id is not null as has_document_reference,case when responsible then v.evidence_id else null end as evidence_id,
    b.state as evidence_state
   from schoolnet_private.s6c_appeal_events v left join schoolnet_private.s6b_incident_evidence b on b.id=v.evidence_id and b.incident_id=i.id
   where v.incident_id=i.id order by v.row_version desc limit p_limit offset p_offset
  ) e;
 end if;
 return jsonb_build_object('responsible',responsible,'decision',original,'appeal',header,'eligible_reviewers',reviewers,'events',events,
 'total',coalesce(a.row_version,0),'incident',jsonb_build_object('id',i.id,'occurred_on',i.occurred_on,'body',i.body,'severity',i.severity));
end $$;
revoke all on function public.schoolnet_s6c_appeal_get(uuid,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6c_appeal_get(uuid,integer,integer) to authenticated;

create function public.schoolnet_s6c_appeal_command(p_incident_id uuid,p_action text,p_operation_id uuid,p_expected_version integer,p_reason text,
 p_decision_version integer default null,p_received_on date default null,p_source_label text default null,p_source_ref text default null,
 p_evidence_id uuid default null,p_reviewer_id uuid default null,p_outcome text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare i schoolnet_private.s6b_incidents%rowtype; sc schoolnet_private.s6a_observations%rowtype; d schoolnet_private.s6c_decisions%rowtype;
 a schoolnet_private.s6c_appeals%rowtype; e schoolnet_private.s6c_appeal_events%rowtype; mandate schoolnet_private.s6c_review_delegations%rowtype;
 responsible boolean; req jsonb; prior_version integer; reason_text text:=btrim(p_reason,E' \t\r\n');
 source_text text:=btrim(p_source_label,E' \t\r\n'); ref_text text:=btrim(p_source_ref,E' \t\r\n'); mandate_ref text;
begin
 if schoolnet_private.s6a_actor_role() is distinct from 'school_admin' then raise exception 'Accès refusé' using errcode='42501';end if;
 select b.* into i from schoolnet_private.s6b_incidents b where b.id=p_incident_id and b.state='taken_in_charge'
 and exists(select 1 from schoolnet_private.s6b_visible_incidents(null) v where v.incident_id=b.id and v.year_current) for update;
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 sc:=schoolnet_private.s6a_lock_scope(i.student_assignment_id);
 if (sc.school_id,sc.school_year_id,sc.class_id,sc.student_id) is distinct from (i.school_id,i.school_year_id,i.class_id,i.student_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 responsible:=i.responsible_id=auth.uid();
 select * into d from schoolnet_private.s6c_decisions where incident_id=i.id and state in ('accepted','rejected') for share;
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into a from schoolnet_private.s6c_appeals where incident_id=i.id for update;
 if p_action in ('register','append','assign','recall') then
  if not responsible then raise exception 'Accès refusé' using errcode='42501';end if;
 elsif p_action in ('return','conclude') then
  if a.incident_id is null or a.reviewer_id is distinct from auth.uid() then raise exception 'Accès refusé' using errcode='42501';end if;
  perform schoolnet_private.s6c_review_lock(a.review_policy_id,a.review_measure_code,a.reviewer_id);
 elsif not responsible then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_action is null or p_action not in ('register','append','assign','return','recall','conclude') or p_operation_id is null
  or p_expected_version is null or p_expected_version<0 or reason_text is null or char_length(reason_text) not between 3 and 3000
  then raise exception 'Commande invalide, motif requis' using errcode='22023';end if;
 if p_action in ('register','append') then
  if p_received_on is null or p_received_on<d.decided_at::date or p_received_on>current_date
   or source_text is null or char_length(source_text) not between 3 and 200 or source_text ~ '[[:cntrl:]]'
   or ref_text is null or char_length(ref_text) not between 3 and 500 then raise exception 'Réception ou source invalide' using errcode='22023';end if;
  if p_action='append' and a.incident_id is not null and p_received_on<a.received_on then raise exception 'Date de complément invalide' using errcode='22023';end if;
 elsif p_received_on is not null or p_source_label is not null or p_source_ref is not null or p_evidence_id is not null then raise exception 'Commande invalide' using errcode='22023';end if;
 if p_action='register' then
  if p_decision_version is null or p_decision_version<>d.row_version then raise exception 'Décision initiale obsolète' using errcode='PT409';end if;
 elsif p_decision_version is not null then raise exception 'Commande invalide' using errcode='22023';end if;
 if (p_action='assign') is distinct from (p_reviewer_id is not null) then raise exception 'Autorité de réexamen requise' using errcode='22023';end if;
 if p_action='conclude' then
  if p_outcome is null or p_outcome not in ('recommend_maintain','recommend_reconsider') then raise exception 'Avis interne requis' using errcode='22023';end if;
 elsif p_outcome is not null then raise exception 'Commande invalide' using errcode='22023';end if;
 req:=jsonb_build_object('action',p_action,'expected_version',p_expected_version,'reason',reason_text,'decision_version',p_decision_version,
  'received_on',p_received_on,'source_label',source_text,'source_ref',ref_text,'evidence_id',p_evidence_id,'reviewer_id',p_reviewer_id,'outcome',p_outcome);
 if a.incident_id is not null then
  if a.decision_version<>d.row_version then raise exception 'Décision initiale incompatible' using errcode='PT409';end if;
  select * into e from schoolnet_private.s6c_appeal_events where incident_id=i.id and operation_id=p_operation_id;
  if found then
   if e.actor_id is distinct from auth.uid() or e.request is distinct from req then raise exception 'Opération incompatible' using errcode='PT409';end if;
   return jsonb_build_object('incident_id',i.id,'state',a.state,'row_version',a.row_version,'event_version',e.row_version,'replayed',true);
  end if;
 end if;
 prior_version:=coalesce(a.row_version,0);
 if prior_version<>p_expected_version then raise exception 'Version incompatible, actualisez' using errcode='PT409';end if;
 if p_evidence_id is not null and not exists(select 1 from schoolnet_private.s6b_incident_evidence where id=p_evidence_id and incident_id=i.id and state='ready')
 then raise exception 'Pièce indisponible' using errcode='PT409';end if;
 if p_action='register' then
  if a.incident_id is not null then raise exception 'Contestation déjà enregistrée' using errcode='PT409';end if;
  insert into schoolnet_private.s6c_appeals(incident_id,decision_version,registered_by,received_on,state,row_version)
   values(i.id,d.row_version,auth.uid(),p_received_on,'received',1) returning * into a;
 else
  if a.incident_id is null or a.state='reviewed' then raise exception 'Transition interdite' using errcode='PT409';end if;
  if p_action='append' then
   if a.state not in ('received','returned') then raise exception 'Reprendre le dossier avant complément' using errcode='PT409';end if;
   update schoolnet_private.s6c_appeals set row_version=row_version+1,updated_at=clock_timestamp() where incident_id=i.id returning * into a;
  elsif p_action='assign' then
   if a.state not in ('received','returned') then raise exception 'Transition interdite' using errcode='PT409';end if;
   if p_reviewer_id in (i.responsible_id,d.proposer_id,d.authority_id) then raise exception 'Autorité de réexamen distincte requise' using errcode='42501';end if;
   perform schoolnet_private.s6c_review_lock(d.policy_id,d.measure_code,p_reviewer_id);
   if exists(select 1 from schoolnet_private.s6b_incident_evidence where incident_id=i.id and state='reserved' and expires_at>clock_timestamp()) then raise exception 'Pièce en attente' using errcode='PT409';end if;
   select * into strict mandate from schoolnet_private.s6c_review_delegations where policy_id=d.policy_id and measure_code=d.measure_code and authority_id=p_reviewer_id;
   mandate_ref:=mandate.review_ref;
   update schoolnet_private.s6c_appeals set state='assigned',review_policy_id=d.policy_id,review_measure_code=d.measure_code,reviewer_id=p_reviewer_id,
    context_fingerprint=schoolnet_private.s6c_context_fingerprint(i.id),row_version=row_version+1,updated_at=clock_timestamp() where incident_id=i.id returning * into a;
  elsif p_action in ('return','recall') then
   if a.state<>'assigned' then raise exception 'Transition interdite' using errcode='PT409';end if;
   select review_ref into mandate_ref from schoolnet_private.s6c_review_delegations where policy_id=a.review_policy_id and measure_code=a.review_measure_code and authority_id=a.reviewer_id;
   update schoolnet_private.s6c_appeals set state=case when p_action='return' then 'returned' else 'received' end,
    review_policy_id=null,review_measure_code=null,reviewer_id=null,context_fingerprint=null,row_version=row_version+1,updated_at=clock_timestamp()
    where incident_id=i.id returning * into a;
  else
   if a.state<>'assigned' or a.reviewer_id in (i.responsible_id,d.proposer_id,d.authority_id) then raise exception 'Transition interdite' using errcode='PT409';end if;
   if a.context_fingerprint<>schoolnet_private.s6c_context_fingerprint(i.id)
    or exists(select 1 from schoolnet_private.s6b_incident_evidence where incident_id=i.id and state='reserved' and expires_at>clock_timestamp()) then raise exception 'Pièces modifiées, reprendre le réexamen' using errcode='PT409';end if;
   select review_ref into mandate_ref from schoolnet_private.s6c_review_delegations where policy_id=a.review_policy_id and measure_code=a.review_measure_code and authority_id=a.reviewer_id;
   update schoolnet_private.s6c_appeals set state='reviewed',review_outcome=p_outcome,reviewed_at=clock_timestamp(),row_version=row_version+1,updated_at=clock_timestamp()
    where incident_id=i.id returning * into a;
  end if;
 end if;
 insert into schoolnet_private.s6c_appeal_events(incident_id,row_version,operation_id,actor_id,action,request,snapshot,evidence_id)
 values(i.id,a.row_version,p_operation_id,auth.uid(),p_action,req,to_jsonb(a)||jsonb_build_object('initial_policy_id',d.policy_id,'initial_measure_code',d.measure_code,'review_ref',mandate_ref),p_evidence_id);
 return jsonb_build_object('incident_id',i.id,'state',a.state,'row_version',a.row_version,'event_version',a.row_version,'replayed',false);
end $$;
revoke all on function public.schoolnet_s6c_appeal_command(uuid,text,uuid,integer,text,integer,date,text,text,uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6c_appeal_command(uuid,text,uuid,integer,text,integer,date,text,text,uuid,uuid,text) to authenticated;


-- Source: s6d_family_information_CANDIDATE_ONLY.sql
-- SCHOOLNET V9 6.D — sandbox only, no activation, no existing enrollment or content edits.
-- No catalogue/authorization seeded. An operator must separately approve communication scope.
create table schoolnet_private.s6d_policy_permissions (
 policy_id uuid primary key references schoolnet_private.s6c_policy_versions(id) on delete restrict,
 approval_ref text not null check(char_length(btrim(approval_ref)) between 3 and 500),
 approved_at timestamptz not null default clock_timestamp(),
 approved_by text not null default session_user,
 revoked_at timestamptz,
 revocation_ref text check(revocation_ref is null or char_length(btrim(revocation_ref)) between 3 and 500),
 check((revoked_at is null)=(revocation_ref is null))
);
create table schoolnet_private.s6d_notices (
 id uuid primary key,
 incident_id uuid not null references schoolnet_private.s6b_incidents(id) on delete restrict,
 decision_version integer not null,
 policy_id uuid not null references schoolnet_private.s6d_policy_permissions(policy_id) on delete restrict,
 parent_id uuid not null,
 parent_link_id uuid not null, -- immutable identity, no FK that could prevent unlinking family
 published_by uuid not null,
 summary text not null check(char_length(btrim(summary)) between 3 and 1500),
 state text not null default 'published' check(state in ('published','withdrawn')),
 published_at timestamptz not null default clock_timestamp(),
 read_at timestamptz,
 withdrawn_at timestamptz,
 withdrawal_reason text check(withdrawal_reason is null or char_length(btrim(withdrawal_reason)) between 3 and 500),
 foreign key(incident_id,decision_version) references schoolnet_private.s6c_decision_events(incident_id,row_version) on delete restrict,
 check((state='withdrawn')=(withdrawn_at is not null and withdrawal_reason is not null))
);
create unique index s6d_one_active_parent on schoolnet_private.s6d_notices(incident_id,parent_id) where state='published';
create index s6d_parent_recent on schoolnet_private.s6d_notices(parent_id,published_at desc,id) where state='published';
create index s6d_notice_decision_idx on schoolnet_private.s6d_notices(incident_id,decision_version);
create index s6d_notice_policy_idx on schoolnet_private.s6d_notices(policy_id);
create table schoolnet_private.s6d_notice_events (
 notice_id uuid not null references schoolnet_private.s6d_notices(id) on delete restrict,
 action text not null check(action in ('publish','read','withdraw')),
 actor_id uuid not null,
 occurred_at timestamptz not null default clock_timestamp(),
 primary key(notice_id,action)
);
alter table schoolnet_private.s6d_policy_permissions enable row level security;
alter table schoolnet_private.s6d_notices enable row level security;
alter table schoolnet_private.s6d_notice_events enable row level security;
revoke all on schoolnet_private.s6d_policy_permissions,schoolnet_private.s6d_notices,schoolnet_private.s6d_notice_events from public,anon,authenticated,service_role;

-- Current official roster and a particular parent_links row, not client child_ids or email.
create function schoolnet_private.s6d_eligible(p_incident uuid)
returns table(parent_id uuid,parent_link_id uuid,parent_name text)
language sql stable security definer set search_path=pg_catalog as $$
 select f.parent_id,f.id,pp.full_name
 from schoolnet_private.s6b_incidents i
 join public.schoolnet_school_student_class_assignments a on (a.id,a.school_id,a.school_year_id,a.class_id,a.student_id)=(i.student_assignment_id,i.school_id,i.school_year_id,i.class_id,i.student_id)
 join public.schoolnet_schools s on s.id=i.school_id and s.status='active'
 join public.school_years y on y.id=i.school_year_id and y.is_current
 join public.classes c on (c.id,c.school_id,c.school_year_id)=(i.class_id,i.school_id,i.school_year_id) and c.learning_context='school'
 join public.profiles sp on sp.id=i.student_id and sp.role::text='student'
 join public.schoolnet_school_memberships sm on sm.school_id=i.school_id and sm.user_id=i.student_id and sm.member_role='student' and sm.status='active' and sm.revoked_at is null
 join public.parent_links f on f.student_id=i.student_id
 join public.profiles pp on pp.id=f.parent_id and pp.role::text='parent'
 join auth.users u on u.id=f.parent_id and u.deleted_at is null and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now())
 where i.id=p_incident and i.state='taken_in_charge' and a.status='active' and a.revoked_at is null
$$;
create function schoolnet_private.s6d_parent_session()
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select coalesce(auth.uid() is not null and exists(
 select 1 from public.profiles p join auth.users u on u.id=p.id join auth.sessions ss on ss.user_id=p.id
 where p.id=auth.uid() and p.role::text='parent' and u.deleted_at is null and not u.is_anonymous
 and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<=now())
 and ss.id::text=auth.jwt()->>'session_id' and (ss.not_after is null or ss.not_after>now())),false)
$$;
create function schoolnet_private.s6d_policy_ok(p_policy uuid,p_incident uuid,p_version integer)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select exists(select 1 from schoolnet_private.s6d_policy_permissions a
 join schoolnet_private.s6c_policy_versions p on p.id=a.policy_id and p.state='active'
 join schoolnet_private.s6c_decisions d on d.policy_id=p.id and d.incident_id=p_incident and d.row_version=p_version and d.state in ('accepted','rejected')
 join schoolnet_private.s6b_incidents i on i.id=d.incident_id and (i.school_id,i.school_year_id)=(p.school_id,p.school_year_id)
 where a.policy_id=p_policy and a.revoked_at is null)
$$;
create function schoolnet_private.s6d_parent_allowed(p_notice uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select schoolnet_private.s6d_parent_session() and exists(
 select 1 from schoolnet_private.s6d_notices n
 join lateral schoolnet_private.s6d_eligible(n.incident_id) e on (e.parent_id,e.parent_link_id)=(n.parent_id,n.parent_link_id)
 where n.id=p_notice and n.parent_id=auth.uid() and n.state='published'
 and schoolnet_private.s6d_policy_ok(n.policy_id,n.incident_id,n.decision_version))
$$;
revoke all on function schoolnet_private.s6d_eligible(uuid),schoolnet_private.s6d_parent_session(),schoolnet_private.s6d_policy_ok(uuid,uuid,integer),schoolnet_private.s6d_parent_allowed(uuid) from public,anon,authenticated,service_role;

-- Restrictive policy composes with either sandbox legacy OR production S4-E.4 policies.
-- New prefix is never visible to global admins or stale/unlinked parent JWTs.
create function schoolnet_private.s6d_notification_visible(p_user uuid,p_event text,p_related uuid,p_url text)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select case when coalesce(p_event like 'schoolnet_s6d:%' or p_url='/app/parent/school-information',false)
 then coalesce(p_event='schoolnet_s6d:published' and p_url='/app/parent/school-information' and p_user=auth.uid()
 and schoolnet_private.s6d_parent_allowed(p_related),false)
 else true end
$$;
revoke all on function schoolnet_private.s6d_notification_visible(uuid,text,uuid,text) from public,anon,authenticated,service_role;
grant execute on function schoolnet_private.s6d_notification_visible(uuid,text,uuid,text) to authenticated;
create policy s6d_notification_select_fence on public.notifications as restrictive for select to authenticated
 using(schoolnet_private.s6d_notification_visible(user_id,event_key,related_id,action_url));
-- Existing notification mark-all remains unchanged for old categories, but never changes family consultation trace.
-- New notice read state is set only by the secure parent-open RPC.
create policy s6d_notification_update_fence on public.notifications as restrictive for update to authenticated
 using(not coalesce(event_key like 'schoolnet_s6d:%' or action_url='/app/parent/school-information',false))
 with check(not coalesce(event_key like 'schoolnet_s6d:%' or action_url='/app/parent/school-information',false));
create policy s6d_notification_insert_fence on public.notifications as restrictive for insert to authenticated
 with check(not coalesce(event_key like 'schoolnet_s6d:%' or action_url='/app/parent/school-information',false));
create policy s6d_notification_delete_fence on public.notifications as restrictive for delete to authenticated
 using(not coalesce(event_key like 'schoolnet_s6d:%' or action_url='/app/parent/school-information',false));

-- Responsible-only view. No decision means no eligible parent directory.
create function public.schoolnet_s6d_staff_get(p_incident_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare d schoolnet_private.s6c_decisions%rowtype; enabled boolean:=false; parents jsonb:='[]'; notices jsonb;
begin
 if not schoolnet_private.s6b_evidence_allowed(p_incident_id) then raise exception 'Accès refusé' using errcode='42501'; end if;
 select * into d from schoolnet_private.s6c_decisions where incident_id=p_incident_id;
 enabled:=coalesce(schoolnet_private.s6d_policy_ok(d.policy_id,p_incident_id,d.row_version),false);
 if enabled then
  select coalesce(jsonb_agg(jsonb_build_object('parent_id',e.parent_id,'parent_link_id',e.parent_link_id,'name',e.parent_name) order by e.parent_name,e.parent_id),'[]') into parents from schoolnet_private.s6d_eligible(p_incident_id) e;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',n.id,'parent_id',n.parent_id,'name',coalesce(p.full_name,'Compte indisponible'),'state',n.state,'summary',n.summary,'published_at',n.published_at,'read_at',n.read_at,'withdrawn_at',n.withdrawn_at,'withdrawal_reason',n.withdrawal_reason,'access_active',n.state='published' and schoolnet_private.s6d_policy_ok(n.policy_id,n.incident_id,n.decision_version) and exists(select 1 from schoolnet_private.s6d_eligible(n.incident_id) e where (e.parent_id,e.parent_link_id)=(n.parent_id,n.parent_link_id))) order by n.published_at desc,n.id),'[]') into notices
 from schoolnet_private.s6d_notices n left join public.profiles p on p.id=n.parent_id where n.incident_id=p_incident_id;
 return jsonb_build_object('enabled',enabled,'decision_version',d.row_version,'parents',parents,'notices',notices);
end $$;

-- One explicit recipient and curated summary. Idempotent UUID; atomically create generic notification + audit event.
create function public.schoolnet_s6d_publish(p_incident_id uuid,p_notice_id uuid,p_decision_version integer,p_parent_link_id uuid,p_summary text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare d schoolnet_private.s6c_decisions%rowtype; e record; n schoolnet_private.s6d_notices%rowtype; summary_text text:=btrim(p_summary,E' \t\r\n');
begin
 perform schoolnet_private.s6b_evidence_lock(p_incident_id);
 if p_notice_id is null or p_decision_version is null or p_parent_link_id is null or summary_text is null or char_length(summary_text) not between 3 and 1500 then raise exception 'Paramètres invalides' using errcode='22023'; end if;
 select * into d from schoolnet_private.s6c_decisions where incident_id=p_incident_id for share;
 perform 1 from schoolnet_private.s6d_policy_permissions a join schoolnet_private.s6c_policy_versions p on p.id=a.policy_id where a.policy_id=d.policy_id for share of a,p;
 if not schoolnet_private.s6d_policy_ok(d.policy_id,p_incident_id,p_decision_version) then raise exception 'Communication non autorisée' using errcode='42501';end if;
 select * into e from schoolnet_private.s6d_eligible(p_incident_id) where parent_link_id=p_parent_link_id;
 if not found then raise exception 'Destinataire non habilité' using errcode='42501';end if;
 perform 1 from public.parent_links f join public.profiles pp on pp.id=f.parent_id join auth.users u on u.id=f.parent_id where f.id=p_parent_link_id for share of f,pp,u;
 if not exists(select 1 from schoolnet_private.s6d_eligible(p_incident_id) a where (a.parent_id,a.parent_link_id)=(e.parent_id,p_parent_link_id)) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into n from schoolnet_private.s6d_notices where id=p_notice_id;
 if found then
  if (n.incident_id,n.decision_version,n.parent_link_id,n.published_by,n.summary) is distinct from (p_incident_id,p_decision_version,p_parent_link_id,auth.uid(),summary_text) then raise exception 'Opération incompatible' using errcode='PT409';end if;
  return jsonb_build_object('id',n.id,'state',n.state,'replayed',true);
 end if;
 if exists(select 1 from schoolnet_private.s6d_notices x where x.incident_id=p_incident_id and x.parent_id=e.parent_id and x.state='published') then raise exception 'Information déjà publiée' using errcode='PT409';end if;
 insert into schoolnet_private.s6d_notices(id,incident_id,decision_version,policy_id,parent_id,parent_link_id,published_by,summary)
 values(p_notice_id,p_incident_id,p_decision_version,d.policy_id,e.parent_id,p_parent_link_id,auth.uid(),summary_text);
 insert into schoolnet_private.s6d_notice_events(notice_id,action,actor_id) values(p_notice_id,'publish',auth.uid());
 insert into public.notifications(user_id,title,body,type,is_read,event_key,related_id,action_url)
 values(e.parent_id,'Nouvelle information scolaire','Consultez votre espace sécurisé.','info',false,'schoolnet_s6d:published',p_notice_id,'/app/parent/school-information');
 return jsonb_build_object('id',p_notice_id,'state','published','replayed',false);
end $$;

create function public.schoolnet_s6d_withdraw(p_incident_id uuid,p_notice_id uuid,p_reason text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare n schoolnet_private.s6d_notices%rowtype; reason_text text:=btrim(p_reason,E' \t\r\n');
begin
 perform schoolnet_private.s6b_evidence_lock(p_incident_id);
 if reason_text is null or char_length(reason_text) not between 3 and 500 then raise exception 'Motif obligatoire' using errcode='22023';end if;
 select * into n from schoolnet_private.s6d_notices where id=p_notice_id and incident_id=p_incident_id for update;
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 if n.state='withdrawn' then
  if n.withdrawal_reason is distinct from reason_text then raise exception 'Opération incompatible' using errcode='PT409';end if;
  return jsonb_build_object('id',n.id,'state',n.state,'replayed',true);
 end if;
 update schoolnet_private.s6d_notices set state='withdrawn',withdrawn_at=clock_timestamp(),withdrawal_reason=reason_text where id=n.id;
 insert into schoolnet_private.s6d_notice_events(notice_id,action,actor_id) values(n.id,'withdraw',auth.uid());
 return jsonb_build_object('id',n.id,'state','withdrawn','replayed',false);
end $$;

-- List only metadata; opening logs the actual consultation, not a notification click.
create function public.schoolnet_s6d_parent_list(p_limit integer default 30,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare rows jsonb;
begin
 if not schoolnet_private.s6d_parent_session() then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000 then raise exception 'Pagination invalide' using errcode='22023';end if;
 select coalesce(jsonb_agg(to_jsonb(v) order by v.published_at desc,v.id),'[]') into rows from (
 select n.id,n.published_at,n.read_at,p.full_name child_name,s.name school_name
 from schoolnet_private.s6d_notices n join schoolnet_private.s6b_incidents i on i.id=n.incident_id
 join public.profiles p on p.id=i.student_id join public.schoolnet_schools s on s.id=i.school_id
 where n.parent_id=auth.uid() and n.state='published' and schoolnet_private.s6d_parent_allowed(n.id)
 order by n.published_at desc,n.id limit p_limit offset p_offset) v;
 return rows;
end $$;

create function public.schoolnet_s6d_parent_open(p_notice_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare n schoolnet_private.s6d_notices%rowtype; i schoolnet_private.s6b_incidents%rowtype; d schoolnet_private.s6c_decisions%rowtype; result jsonb;
begin
 if not schoolnet_private.s6d_parent_allowed(p_notice_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into n from schoolnet_private.s6d_notices where id=p_notice_id for update;
 select * into i from schoolnet_private.s6b_incidents where id=n.incident_id;
 -- Lock all revocable live relations before recheck. Does not mutate memberships/links.
 perform 1 from public.parent_links f join public.profiles pp on pp.id=f.parent_id join auth.users u on u.id=f.parent_id
 join auth.sessions ss on ss.user_id=u.id and ss.id::text=auth.jwt()->>'session_id'
 where f.id=n.parent_link_id for share of f,pp,u,ss;
 perform 1 from public.schoolnet_school_student_class_assignments a join public.schoolnet_schools s on s.id=a.school_id
 join public.classes c on c.id=a.class_id join public.school_years y on y.id=a.school_year_id
 join public.profiles sp on sp.id=a.student_id join public.schoolnet_school_memberships sm on sm.school_id=a.school_id and sm.user_id=a.student_id and sm.member_role='student'
 where a.id=i.student_assignment_id for share of a,s,c,y,sp,sm;
 perform 1 from schoolnet_private.s6d_policy_permissions a join schoolnet_private.s6c_policy_versions p on p.id=a.policy_id where a.policy_id=n.policy_id for share of a,p;
 if not schoolnet_private.s6d_parent_allowed(p_notice_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into d from schoolnet_private.s6c_decisions where incident_id=n.incident_id;
 if n.read_at is null then
  update schoolnet_private.s6d_notices set read_at=clock_timestamp() where id=n.id returning * into n;
  insert into schoolnet_private.s6d_notice_events(notice_id,action,actor_id) values(n.id,'read',auth.uid());
  update public.notifications set is_read=true where user_id=auth.uid() and event_key='schoolnet_s6d:published' and related_id=n.id;
 end if;
 select jsonb_build_object('id',n.id,'published_at',n.published_at,'read_at',n.read_at,'child_name',p.full_name,'school_name',s.name,
 'decision_date',d.decided_at,'decision_state',d.state,'summary',n.summary) into result from public.profiles p cross join public.schoolnet_schools s where p.id=i.student_id and s.id=i.school_id;
 return result;
end $$;
revoke all on function public.schoolnet_s6d_staff_get(uuid),public.schoolnet_s6d_publish(uuid,uuid,integer,uuid,text),public.schoolnet_s6d_withdraw(uuid,uuid,text),public.schoolnet_s6d_parent_list(integer,integer),public.schoolnet_s6d_parent_open(uuid) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6d_staff_get(uuid),public.schoolnet_s6d_publish(uuid,uuid,integer,uuid,text),public.schoolnet_s6d_withdraw(uuid,uuid,text),public.schoolnet_s6d_parent_list(integer,integer),public.schoolnet_s6d_parent_open(uuid) to authenticated;


-- Source: s6e_followup_CANDIDATE_ONLY.sql
-- SCHOOLNET V9 6.E, sandbox-only candidate. Private administrative follow-up.
-- No sanction execution, no calculated regulatory deadline, no notification, no enrollment writes.
create table schoolnet_private.s6e_tasks (
 id uuid primary key,
 incident_id uuid not null references schoolnet_private.s6b_incidents(id) on delete restrict,
 kind text not null check(kind in ('instruction','measure','appeal','family')),
 due_on date not null,
 state text not null default 'open' check(state in ('open','done','cancelled')),
 row_version integer not null default 1 check(row_version>0),
 created_by uuid not null references public.profiles(id) on delete restrict,
 created_at timestamptz not null default clock_timestamp(),
 updated_at timestamptz not null default clock_timestamp()
);
create unique index s6e_task_one_open_kind on schoolnet_private.s6e_tasks(incident_id,kind) where state='open';
create index s6e_task_incident_idx on schoolnet_private.s6e_tasks(incident_id,created_at desc,id);
create table schoolnet_private.s6e_task_events (
 task_id uuid not null references schoolnet_private.s6e_tasks(id) on delete restrict,
 row_version integer not null check(row_version>0),
 operation_id uuid not null,
 actor_id uuid not null references public.profiles(id) on delete restrict,
 action text not null check(action in ('create','reschedule','complete','cancel')),
 request jsonb not null,
 state_after text not null check(state_after in ('open','done','cancelled')),
 due_on date not null,
 reason text check(reason is null or char_length(btrim(reason)) between 3 and 500),
 occurred_at timestamptz not null default clock_timestamp(),
 primary key(task_id,row_version),unique(task_id,operation_id)
);
alter table schoolnet_private.s6e_tasks enable row level security;
alter table schoolnet_private.s6e_task_events enable row level security;
revoke all on schoolnet_private.s6e_tasks,schoolnet_private.s6e_task_events from public,anon,authenticated,service_role;

-- Only the existing school administrator's live scope: current-year submitted incidents
-- and ONLY the incidents for which that actor is the assigned responsible.
-- No facts, descriptions, raw decision reasons, evidence paths or family identities.
create function schoolnet_private.s6e_case_rows(p_school uuid,p_class uuid)
returns table(incident_id uuid,school_id uuid,class_id uuid,student_name text,school_name text,class_name text,occurred_on date,incident_state text,instruction_state text,decision_state text,appeal_state text,stage text,
 notification_count integer,read_count integer,withdrawn_count integer,tasks_open integer,tasks_today integer,tasks_overdue integer,tasks_done integer,tasks_cancelled integer,next_due_on date,journal_ok boolean)
language sql stable security definer set search_path=pg_catalog as $$
 with scope as materialized (
  select i.id,i.school_id,i.class_id,v.student_name,v.school_name,v.class_name,i.occurred_on,i.state,i.row_version,i.responsible_id
  from schoolnet_private.s6b_visible_incidents(p_class) v join schoolnet_private.s6b_incidents i on i.id=v.incident_id
  where schoolnet_private.s6a_actor_role()='school_admin' and v.year_current and (p_school is null or i.school_id=p_school)
   and (i.state='submitted' or (i.state='taken_in_charge' and i.responsible_id=auth.uid()))
 )
 select s.id,s.school_id,s.class_id,s.student_name,s.school_name,s.class_name,s.occurred_on,s.state,
  t.state,d.state,a.state,
  case when s.state='submitted' then 'submitted' when a.state in ('received','assigned','returned') then 'appeal'
   when d.state in ('accepted','rejected') then 'final_decision' when d.state='proposed' then 'decision' else 'instruction' end,
  f.published,f.read_count,f.withdrawn,k.open_count,k.today_count,k.overdue,k.done_count,k.cancelled,k.next_due,
  coalesce(bj.n=s.row_version and bj.latest_version=s.row_version and bj.latest_state=s.state,false)
  and (t.incident_id is null or coalesce(tj.n=t.row_version and tj.latest_version=t.row_version and tj.latest_state=t.state,false))
  and (d.incident_id is null or coalesce(dj.n=d.row_version and dj.latest_version=d.row_version and dj.latest_state=d.state,false))
  and (a.incident_id is null or coalesce(aj.n=a.row_version and aj.latest_version=a.row_version and aj.latest_state=a.state,false))
  and f.ok and k.ok
 from scope s
 left join schoolnet_private.s6c_instructions t on t.incident_id=s.id and s.responsible_id=auth.uid()
 left join schoolnet_private.s6c_decisions d on d.incident_id=s.id and s.responsible_id=auth.uid()
 left join schoolnet_private.s6c_appeals a on a.incident_id=s.id and s.responsible_id=auth.uid()
 cross join lateral (select count(*)::integer n,max(e.row_version) latest_version,(array_agg(e.state_after order by e.row_version desc))[1] latest_state from schoolnet_private.s6b_incident_events e where e.incident_id=s.id) bj
 cross join lateral (select count(*)::integer n,max(e.row_version) latest_version,(array_agg(e.state_after order by e.row_version desc))[1] latest_state from schoolnet_private.s6c_instruction_events e where e.incident_id=t.incident_id) tj
 cross join lateral (select count(*)::integer n,max(e.row_version) latest_version,(array_agg(e.snapshot->>'state' order by e.row_version desc))[1] latest_state from schoolnet_private.s6c_decision_events e where e.incident_id=d.incident_id) dj
 cross join lateral (select count(*)::integer n,max(e.row_version) latest_version,(array_agg(e.snapshot->>'state' order by e.row_version desc))[1] latest_state from schoolnet_private.s6c_appeal_events e where e.incident_id=a.incident_id) aj
 cross join lateral (
  select count(*) filter(where n.state='published')::integer published,count(*) filter(where n.read_at is not null)::integer read_count,
   count(*) filter(where n.state='withdrawn')::integer withdrawn,
   coalesce(bool_and(exists(select 1 from schoolnet_private.s6d_notice_events e where e.notice_id=n.id and e.action='publish' and e.actor_id=n.published_by)
    and (n.read_at is not null)=exists(select 1 from schoolnet_private.s6d_notice_events e where e.notice_id=n.id and e.action='read' and e.actor_id=n.parent_id)
    and (n.state='withdrawn')=exists(select 1 from schoolnet_private.s6d_notice_events e where e.notice_id=n.id and e.action='withdraw')
    and (select count(*) from schoolnet_private.s6d_notice_events e where e.notice_id=n.id)=1+(n.read_at is not null)::int+(n.state='withdrawn')::int),true) ok
  from schoolnet_private.s6d_notices n where n.incident_id=s.id and s.responsible_id=auth.uid()
 ) f
 cross join lateral (
  select count(*) filter(where x.state='open')::integer open_count,
   count(*) filter(where x.state='open' and x.due_on=current_date)::integer today_count,
   count(*) filter(where x.state='open' and x.due_on<current_date)::integer overdue,
   count(*) filter(where x.state='done')::integer done_count,count(*) filter(where x.state='cancelled')::integer cancelled,
   min(x.due_on) filter(where x.state='open') next_due,
   coalesce(bool_and(coalesce(j.n=x.row_version and j.latest_version=x.row_version and j.latest_state=x.state and j.latest_due=x.due_on,false)),true) ok
  from schoolnet_private.s6e_tasks x
  cross join lateral(select count(*)::integer n,max(e.row_version) latest_version,(array_agg(e.state_after order by e.row_version desc))[1] latest_state,(array_agg(e.due_on order by e.row_version desc))[1] latest_due from schoolnet_private.s6e_task_events e where e.task_id=x.id) j
  where x.incident_id=s.id and s.responsible_id=auth.uid()
 ) k
$$;
revoke all on function schoolnet_private.s6e_case_rows(uuid,uuid) from public,anon,authenticated,service_role;

-- Stats and list from the SAME filtered snapshot; aggregate is suitable for non-nominative export.
create function public.schoolnet_s6e_dashboard(p_school_id uuid default null,p_class_id uuid default null,p_stage text default 'all',p_limit integer default 30,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare result jsonb;
begin
 if schoolnet_private.s6a_actor_role() is distinct from 'school_admin' then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_stage is null or p_stage not in ('all','submitted','instruction','decision','appeal','final_decision') or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 10000 then raise exception 'Filtres invalides' using errcode='22023';end if;
 with scope as materialized(select * from schoolnet_private.s6e_case_rows(p_school_id,p_class_id)),
 selected as materialized(select * from scope where p_stage='all' or stage=p_stage),
 metrics as (
  select count(*)::integer dossiers,count(*) filter(where stage='submitted')::integer submitted,
   count(*) filter(where incident_state='taken_in_charge')::integer owned,
   count(*) filter(where stage='instruction')::integer instruction,count(*) filter(where stage='decision')::integer proposed,
   count(*) filter(where decision_state='accepted')::integer accepted,count(*) filter(where decision_state='rejected')::integer rejected,
   count(*) filter(where stage='appeal')::integer appeals_pending,count(*) filter(where appeal_state='reviewed')::integer appeals_reviewed,
   coalesce(sum(notification_count),0)::integer notifications_published,coalesce(sum(read_count),0)::integer notifications_read,
   coalesce(sum(withdrawn_count),0)::integer notifications_withdrawn,coalesce(sum(tasks_open),0)::integer tasks_open,
   coalesce(sum(tasks_today),0)::integer tasks_today,coalesce(sum(tasks_overdue),0)::integer tasks_overdue,
   coalesce(sum(tasks_done),0)::integer tasks_done,coalesce(sum(tasks_cancelled),0)::integer tasks_cancelled,
   count(*) filter(where not journal_ok)::integer journal_anomalies from selected
 ),
 page as (select * from selected order by next_due_on nulls last,occurred_on desc,incident_id limit p_limit offset p_offset)
 select jsonb_build_object('as_of',current_date,'metrics',to_jsonb(m),'rows',(select coalesce(jsonb_agg(to_jsonb(page) order by next_due_on nulls last,occurred_on desc,incident_id),'[]'::jsonb) from page),
 'schools',(select coalesce(jsonb_agg(to_jsonb(v) order by v.school_name,v.school_id),'[]') from (select distinct school_id,school_name from scope) v),
 'classes',(select coalesce(jsonb_agg(to_jsonb(v) order by v.class_name,v.class_id),'[]') from (select distinct class_id,class_name,school_id from scope) v))
 into result from metrics m;
 return result;
end $$;

-- A task documents an administrative follow-up ONLY. Eligibility changes with the
-- underlying case. Existing tasks can always be completed/cancelled by its responsible.
create function schoolnet_private.s6e_allowed_kinds(p_incident uuid)
returns text[] language sql stable security definer set search_path=pg_catalog as $$
 select array_remove(array[
  case when d.state is null or d.state in ('proposed','returned','withdrawn') then 'instruction' end,
  case when d.state='accepted' then 'measure' end,
  case when a.state in ('received','assigned','returned') then 'appeal' end,
  case when d.state in ('accepted','rejected') and schoolnet_private.s6d_policy_ok(d.policy_id,p_incident,d.row_version) then 'family' end],null)
 from schoolnet_private.s6b_incidents i
 left join schoolnet_private.s6c_decisions d on d.incident_id=i.id
 left join schoolnet_private.s6c_appeals a on a.incident_id=i.id
 where i.id=p_incident
$$;
revoke all on function schoolnet_private.s6e_allowed_kinds(uuid) from public,anon,authenticated,service_role;
create function public.schoolnet_s6e_task_get(p_incident_id uuid,p_limit integer default 20,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare response jsonb; ends_on date;
begin
 if not schoolnet_private.s6b_evidence_allowed(p_incident_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 30 or p_offset is null or p_offset not between 0 and 10000 then raise exception 'Pagination invalide' using errcode='22023';end if;
 select y.ends_on into ends_on from schoolnet_private.s6b_incidents i join public.school_years y on y.id=i.school_year_id where i.id=p_incident_id;
 select jsonb_build_object('incident_id',p_incident_id,'as_of',current_date,'year_ends_on',ends_on,
 'allowed_kinds',to_jsonb(schoolnet_private.s6e_allowed_kinds(p_incident_id)),
 'total',(select count(*) from schoolnet_private.s6e_tasks where incident_id=p_incident_id),
 'open_kinds',(select coalesce(jsonb_agg(kind),'[]') from schoolnet_private.s6e_tasks where incident_id=p_incident_id and state='open'),
 'tasks',(select coalesce(jsonb_agg(to_jsonb(v) order by v.created_at desc,v.id),'[]') from (
  select x.id,x.kind,x.due_on,x.state,x.row_version,x.created_at,x.updated_at,
   (select coalesce(jsonb_agg(to_jsonb(e) order by e.version desc),'[]') from (select z.row_version version,z.action,z.state_after,z.due_on,z.reason,z.occurred_at from schoolnet_private.s6e_task_events z where z.task_id=x.id order by z.row_version desc limit 10) e) events
  from schoolnet_private.s6e_tasks x where x.incident_id=p_incident_id order by x.created_at desc,x.id limit p_limit offset p_offset
 ) v)) into response;
 return response;
end $$;

create function public.schoolnet_s6e_task_command(p_incident_id uuid,p_task_id uuid,p_operation_id uuid,p_action text,p_expected_version integer,p_kind text default null,p_due_on date default null,p_reason text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare t schoolnet_private.s6e_tasks%rowtype; e schoolnet_private.s6e_task_events%rowtype; found_task boolean; deadline date; reason_text text:=btrim(p_reason,E' \t\r\n'); req jsonb;
begin
 perform schoolnet_private.s6b_evidence_lock(p_incident_id);
 if p_task_id is null or p_operation_id is null or p_action is null or p_action not in ('create','reschedule','complete','cancel') or p_expected_version is null or p_expected_version<0 then raise exception 'Commande invalide' using errcode='22023';end if;
 if p_action='create' then
  if p_expected_version<>0 or p_kind is null or p_kind not in ('instruction','measure','appeal','family') or p_due_on is null or p_reason is not null then raise exception 'Tâche invalide' using errcode='22023';end if;
 else
  if p_kind is not null or reason_text is null or char_length(reason_text) not between 3 and 500 or (p_action='reschedule')<>(p_due_on is not null) then raise exception 'Motif ou date invalide' using errcode='22023';end if;
 end if;
 req:=jsonb_build_object('action',p_action,'expected',p_expected_version,'kind',p_kind,'due_on',p_due_on,'reason',reason_text);
 select * into t from schoolnet_private.s6e_tasks where id=p_task_id for update;
 found_task:=found;
 if found_task and t.incident_id<>p_incident_id then raise exception 'Accès refusé' using errcode='42501';end if;
 if found_task then
  select * into e from schoolnet_private.s6e_task_events where task_id=t.id and operation_id=p_operation_id;
  if found then
   if e.actor_id is distinct from auth.uid() or e.request is distinct from req then raise exception 'Opération incompatible' using errcode='PT409';end if;
   return jsonb_build_object('id',t.id,'state',t.state,'row_version',t.row_version,'replayed',true);
  end if;
 end if;
 if p_due_on is not null then
  select y.ends_on into deadline from schoolnet_private.s6b_incidents i join public.school_years y on y.id=i.school_year_id where i.id=p_incident_id;
  if p_due_on<current_date or p_due_on>deadline then raise exception 'Échéance administrative hors année active' using errcode='22023';end if;
 end if;
 if p_action='create' then
  if found_task then raise exception 'Tâche déjà créée' using errcode='PT409';end if;
  if not coalesce(p_kind=any(schoolnet_private.s6e_allowed_kinds(p_incident_id)),false) then raise exception 'Suivi indisponible pour ce dossier' using errcode='42501';end if;
  if exists(select 1 from schoolnet_private.s6e_tasks where incident_id=p_incident_id and kind=p_kind and state='open') then raise exception 'Suivi déjà ouvert' using errcode='PT409';end if;
  insert into schoolnet_private.s6e_tasks(id,incident_id,kind,due_on,created_by) values(p_task_id,p_incident_id,p_kind,p_due_on,auth.uid()) returning * into t;
 else
  if not found_task then raise exception 'Accès refusé' using errcode='42501';end if;
  if t.row_version<>p_expected_version then raise exception 'Version modifiée' using errcode='PT409';end if;
  if t.state<>'open' then raise exception 'Suivi déjà clos' using errcode='22023';end if;
  update schoolnet_private.s6e_tasks set due_on=coalesce(p_due_on,due_on),state=case p_action when 'complete' then 'done' when 'cancel' then 'cancelled' else 'open' end,
   row_version=row_version+1,updated_at=clock_timestamp() where id=t.id returning * into t;
 end if;
 insert into schoolnet_private.s6e_task_events(task_id,row_version,operation_id,actor_id,action,request,state_after,due_on,reason)
 values(t.id,t.row_version,p_operation_id,auth.uid(),p_action,req,t.state,t.due_on,reason_text);
 return jsonb_build_object('id',t.id,'state',t.state,'row_version',t.row_version,'replayed',false);
end $$;
revoke all on function public.schoolnet_s6e_dashboard(uuid,uuid,text,integer,integer),public.schoolnet_s6e_task_get(uuid,integer,integer),public.schoolnet_s6e_task_command(uuid,uuid,uuid,text,integer,text,date,text) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6e_dashboard(uuid,uuid,text,integer,integer),public.schoolnet_s6e_task_get(uuid,integer,integer),public.schoolnet_s6e_task_command(uuid,uuid,uuid,text,integer,text,date,text) to authenticated;


do $verify$ begin
 if (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='schoolnet_private' and c.relkind='r' and c.relname ~ '^s6[c-e]_' and c.relrowsecurity)<>15 then raise exception 'Private RLS tables incomplete';end if;
 if exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace cross join (values('anon'),('authenticated'),('service_role')) a(role) where n.nspname='schoolnet_private' and c.relkind='r' and c.relname ~ '^s6[c-e]_' and has_table_privilege(a.role,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')) then raise exception 'Direct ACL exposed';end if;
 if (select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname ~ '^schoolnet_s6[c-e]_' and p.prosecdef and 'search_path=pg_catalog'=any(p.proconfig) and not has_function_privilege('anon',p.oid,'EXECUTE') and not has_function_privilege('service_role',p.oid,'EXECUTE') and has_function_privilege('authenticated',p.oid,'EXECUTE'))<>14 then raise exception 'RPC ACL';end if;
 if exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='schoolnet_private' and p.proname ~ '^s6[c-e]_' and p.proname<>'s6d_notification_visible' and (has_function_privilege('anon',p.oid,'EXECUTE') or has_function_privilege('authenticated',p.oid,'EXECUTE') or has_function_privilege('service_role',p.oid,'EXECUTE'))) then raise exception 'Private configurator exposed';end if;
 if exists(select 1 from schoolnet_private.s6c_policy_versions) or exists(select 1 from schoolnet_private.s6d_policy_permissions) or exists(select 1 from schoolnet_private.s6c_decisions) or exists(select 1 from schoolnet_private.s6d_notices) then raise exception 'Governance lock not empty';end if;
 if (select count(*) from pg_policies where schemaname='public' and tablename='notifications' and policyname like 's6d_notification_%_fence' and permissive='RESTRICTIVE')<>4 then raise exception 'Notification fences';end if;
end $verify$;
