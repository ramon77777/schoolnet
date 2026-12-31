begin;
set local lock_timeout='5s';
set local statement_timeout='120s';
-- SCHOOLNET V9 / 7.R — real financial mode, separate ledger.
-- Reuses the qualified 7.A–7.F calculation and correction algorithms and the approved 7.I PDF layout.
-- No seed, no activation, no payment processing, no changes to TEST, registrations, R2.5 or discipline.
-- Only the installation owner may approve a scope in a separate, explicitly authorized business operation.
do $preflight$
begin
 if to_regnamespace('schoolnet_finance_real') is not null or to_regnamespace('schoolnet_finance_real_rpc') is not null then raise exception 'Real ledger already exists';end if;
 if to_regprocedure('schoolnet_private.s6a_actor_role()') is null then raise exception 'School role/session check missing';end if;
end $preflight$;
create schema schoolnet_finance_real;
revoke all on schema schoolnet_finance_real from public,anon,authenticated,service_role;
create schema schoolnet_finance_real_rpc;
revoke all on schema schoolnet_finance_real_rpc from public,anon,authenticated,service_role;
grant usage on schema schoolnet_finance_real_rpc to authenticated;
create table schoolnet_finance_real.scopes(
 school_id uuid not null references public.schoolnet_schools(id) on delete restrict,
 school_year_id uuid not null references public.school_years(id) on delete restrict,
 enabled boolean not null default false,
 approval_reference text,
 signer_title text,
 approved_by uuid references public.profiles(id) on delete restrict,
 approved_at timestamptz,
 created_at timestamptz not null default clock_timestamp(),
 primary key(school_id,school_year_id),
 check(not enabled or (approval_reference is not null and char_length(btrim(approval_reference)) between 3 and 200
  and approval_reference !~ '[[:cntrl:]]' and signer_title is not null and char_length(btrim(signer_title)) between 3 and 100
  and signer_title !~ '[[:cntrl:]]' and approved_by is not null and approved_at is not null))
);
alter table schoolnet_finance_real.scopes enable row level security;
revoke all on schoolnet_finance_real.scopes from public,anon,authenticated,service_role;
-- Reused A
create table schoolnet_finance_real.s7a_tariffs (
 id uuid primary key,
 school_id uuid not null references public.schoolnet_schools(id) on delete restrict,
 school_year_id uuid not null references public.school_years(id) on delete restrict,
 level_id bigint not null references public.levels(id) on delete restrict,
 version_number integer not null check(version_number>0),
 revision integer not null check(revision>0),
 state text not null check(state in('draft','active','superseded','discarded')),
 currency text not null default 'XOF' check(currency='XOF'),
 items jsonb not null check(jsonb_typeof(items)='array' and jsonb_array_length(items) between 1 and 20),
 created_by uuid not null references public.profiles(id) on delete restrict,
 updated_by uuid not null references public.profiles(id) on delete restrict,
 created_at timestamptz not null default clock_timestamp(),
 updated_at timestamptz not null default clock_timestamp(),
 published_at timestamptz,
 closed_at timestamptz,
 unique(school_id,school_year_id,level_id,version_number),
 check((state in('active','superseded'))=(published_at is not null)),
 check((state in('superseded','discarded'))=(closed_at is not null))
);
create unique index s7a_one_draft on schoolnet_finance_real.s7a_tariffs(school_id,school_year_id,level_id) where state='draft';
create unique index s7a_one_active on schoolnet_finance_real.s7a_tariffs(school_id,school_year_id,level_id) where state='active';
create table schoolnet_finance_real.s7a_tariff_events (
 tariff_id uuid not null references schoolnet_finance_real.s7a_tariffs(id) on delete restrict,
 revision integer not null check(revision>0),
 operation_id uuid not null,
 actor_id uuid not null references public.profiles(id) on delete restrict,
 action text not null check(action in('create','edit','publish','supersede','discard')),
 reason text not null check(char_length(btrim(reason)) between 3 and 500),
 request jsonb not null,
 snapshot jsonb not null,
 occurred_at timestamptz not null default clock_timestamp(),
 primary key(tariff_id,revision),unique(tariff_id,operation_id)
);
alter table schoolnet_finance_real.s7a_tariffs enable row level security;
alter table schoolnet_finance_real.s7a_tariff_events enable row level security;
revoke all on schoolnet_finance_real.s7a_tariffs,schoolnet_finance_real.s7a_tariff_events from public,anon,authenticated,service_role;

create function schoolnet_finance_real.s7a_allowed(p_school uuid,p_year uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select coalesce(schoolnet_private.s6a_actor_role()='school_admin' and exists(
 select 1 from schoolnet_finance_real.scopes g
 join public.schoolnet_school_memberships m on m.school_id=g.school_id and m.user_id=auth.uid()
 join public.schoolnet_schools s on s.id=g.school_id and s.status='active'
 where g.school_id=p_school and g.school_year_id=p_year and g.enabled
 and m.member_role='school_admin' and m.status='active' and m.revoked_at is null),false)
$$;
create function schoolnet_finance_real.require_scope(p_school uuid,p_year uuid)
returns void language plpgsql security definer set search_path=pg_catalog as $$
begin
 if not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Gestion financière réelle non ouverte pour ce périmètre' using errcode='42501';end if;
 perform 1 from schoolnet_finance_real.scopes g
 join public.schoolnet_school_memberships m on m.school_id=g.school_id and m.user_id=auth.uid()
 join public.schoolnet_schools s on s.id=g.school_id and s.status='active'
 join auth.sessions ss on ss.user_id=m.user_id and ss.id::text=auth.jwt()->>'session_id' and (ss.not_after is null or ss.not_after>now())
 where g.school_id=p_school and g.school_year_id=p_year and g.enabled
 and m.member_role='school_admin' and m.status='active' and m.revoked_at is null for share of g,m,s,ss;
 if not found or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Gestion financière réelle non ouverte pour ce périmètre' using errcode='42501';end if;
end $$;
revoke all on function schoolnet_finance_real.require_scope(uuid,uuid) from public,anon,authenticated,service_role;
create function schoolnet_finance_real.s7a_scope_lock(p_school uuid,p_year uuid,p_level bigint)
returns public.school_years language plpgsql security definer set search_path=pg_catalog as $$
declare y public.school_years%rowtype;
begin
 if not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 perform 1 from public.schoolnet_school_memberships m join public.schoolnet_schools s on s.id=m.school_id and s.status='active'
 where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null for share of m,s;
 if not found or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into y from public.school_years where id=p_year and is_current for share;
 if not found or not exists(select 1 from public.classes where school_id=p_school and school_year_id=p_year and level_id=p_level and learning_context='school') then raise exception 'Année active et niveau existant requis' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school::text||'/'||p_year::text||'/'||p_level::text,7001));
 return y;
end $$;
create function schoolnet_finance_real.s7a_normalize(p_items jsonb,p_start date,p_end date)
returns jsonb language plpgsql immutable set search_path=pg_catalog as $$
declare item jsonb; inst jsonb; out_items jsonb:='[]'; out_inst jsonb; code text; label text; reason text; codes text[]:='{}'; due_dates date[]; due date; gross bigint; discount bigint; amount bigint; total bigint;
begin
 if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 20 or octet_length(p_items::text)>80000 then raise exception 'De 1 à 20 frais requis' using errcode='22023';end if;
 for item in select value from jsonb_array_elements(p_items) loop
   if jsonb_typeof(item) is distinct from 'object' or (item-ARRAY['code','label','gross','discount','discount_reason','installments']::text[])<>'{}'::jsonb then raise exception 'Frais invalide' using errcode='22023';end if;
   if jsonb_typeof(item->'code') is distinct from 'string' or jsonb_typeof(item->'label') is distinct from 'string' or (item ? 'discount_reason' and jsonb_typeof(item->'discount_reason') not in ('string','null')) then raise exception 'Libellé, code et motif textuels requis' using errcode='22023';end if;
   code:=btrim(item->>'code');label:=btrim(item->>'label');reason:=nullif(btrim(item->>'discount_reason'),'');
   if code is null or code !~ '^[A-Z][A-Z0-9_-]{1,39}$' or code=any(codes) or label is null or char_length(label) not between 3 and 120 then raise exception 'Code unique et libellé requis' using errcode='22023';end if;
   if jsonb_typeof(item->'gross') is distinct from 'number' or jsonb_typeof(item->'discount') is distinct from 'number'
   or (item->>'gross') !~ '^[0-9]{1,10}$' or (item->>'discount') !~ '^[0-9]{1,10}$' then raise exception 'Montants entiers XOF requis' using errcode='22023';end if;
   gross:=(item->>'gross')::bigint;discount:=(item->>'discount')::bigint;
   if gross not between 1 and 1000000000 or discount>gross or discount<0 then raise exception 'Montant ou remise hors limites' using errcode='22023';end if;
   if (discount>0 and (reason is null or char_length(reason) not between 3 and 500)) or (discount=0 and reason is not null) then raise exception 'Motif de remise requis uniquement si remise' using errcode='22023';end if;
   if jsonb_typeof(item->'installments') is distinct from 'array' or jsonb_array_length(item->'installments')>12 then raise exception 'Échéancier invalide (12 échéances maximum par frais)' using errcode='22023';end if;
   total:=0;out_inst:='[]';due_dates:='{}';
   for inst in select value from jsonb_array_elements(item->'installments') loop
     if jsonb_typeof(inst) is distinct from 'object' or (inst-ARRAY['due_on','amount']::text[])<>'{}'::jsonb or coalesce(inst->>'due_on','') !~ '^\d{4}-\d{2}-\d{2}$' or jsonb_typeof(inst->'amount') is distinct from 'number' or (inst->>'amount') !~ '^[0-9]{1,10}$' then raise exception 'Date et montant XOF requis' using errcode='22023';end if;
     begin due:=(inst->>'due_on')::date;exception when datetime_field_overflow or invalid_datetime_format then raise exception 'Date invalide' using errcode='22023';end;
     amount:=(inst->>'amount')::bigint;
     if due<p_start or due>p_end or due=any(due_dates) or amount not between 1 and 1000000000 then raise exception 'Échéance hors année, dupliquée ou invalide' using errcode='22023';end if;
     total:=total+amount;due_dates:=array_append(due_dates,due);
     out_inst:=out_inst||jsonb_build_array(jsonb_build_object('due_on',due,'amount',amount));
   end loop;
   if total<>gross-discount then raise exception 'Somme des échéances différente du montant net' using errcode='22023';end if;
   select coalesce(jsonb_agg(v order by v->>'due_on'),'[]') into out_inst from jsonb_array_elements(out_inst) a(v);
   if code ~* '^(TEST|SBX|SPECIMEN|SIMULATION)' or label ~* '(^|[^[:alnum:]])(TEST|SBX|SPECIMEN|SPÉCIMEN|SIMULATION)([^[:alnum:]]|$)' then raise exception 'Les frais de démonstration sont interdits dans le registre réel' using errcode='22023';end if;
   codes:=array_append(codes,code);
   out_items:=out_items||jsonb_build_array(jsonb_build_object('code',code,'label',label,'gross',gross,'discount',discount,'discount_reason',reason,'installments',out_inst));
 end loop;
 return out_items;
end $$;
create function schoolnet_finance_real.s7a_snapshot(p_id uuid)
returns jsonb language sql stable security definer set search_path=pg_catalog as $$
 select to_jsonb(t)||jsonb_build_object('gross_total',(select sum((i->>'gross')::bigint) from jsonb_array_elements(t.items) a(i)),
 'discount_total',(select sum((i->>'discount')::bigint) from jsonb_array_elements(t.items) a(i)),
 'net_total',(select sum((i->>'gross')::bigint-(i->>'discount')::bigint) from jsonb_array_elements(t.items) a(i)))
 from schoolnet_finance_real.s7a_tariffs t where t.id=p_id
$$;
create function schoolnet_finance_real.s7a_record(p_id uuid,p_operation uuid,p_action text,p_reason text,p_request jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare snap jsonb;
begin
 snap:=schoolnet_finance_real.s7a_snapshot(p_id);
 insert into schoolnet_finance_real.s7a_tariff_events(tariff_id,revision,operation_id,actor_id,action,reason,request,snapshot)
 values(p_id,(snap->>'revision')::integer,p_operation,auth.uid(),p_action,p_reason,p_request,snap);
 return snap;
end $$;
revoke all on function schoolnet_finance_real.s7a_allowed(uuid,uuid),schoolnet_finance_real.s7a_scope_lock(uuid,uuid,bigint),schoolnet_finance_real.s7a_normalize(jsonb,date,date),schoolnet_finance_real.s7a_snapshot(uuid),schoolnet_finance_real.s7a_record(uuid,uuid,text,text,jsonb) from public,anon,authenticated,service_role;

create function schoolnet_finance_real_rpc.schoolnet_s7a_context()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 if schoolnet_private.s6a_actor_role() is distinct from 'school_admin' then raise exception 'Accès refusé' using errcode='42501';end if;
 return jsonb_build_object('mode','REAL',
 'schools',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'code',s.code) order by s.name) from public.schoolnet_schools s where exists(select 1 from schoolnet_finance_real.scopes g where g.school_id=s.id and schoolnet_finance_real.s7a_allowed(g.school_id,g.school_year_id))),'[]'),
 'years',coalesce((select jsonb_agg(jsonb_build_object('id',y.id,'name',y.name,'starts_on',y.starts_on,'ends_on',y.ends_on,'is_current',y.is_current) order by y.starts_on desc) from public.school_years y where exists(select 1 from schoolnet_finance_real.scopes g where g.school_year_id=y.id and schoolnet_finance_real.s7a_allowed(g.school_id,g.school_year_id))),'[]'),
 'levels',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'name',l.name) order by l.order_index,l.id) from public.levels l where exists(select 1 from public.classes c join schoolnet_finance_real.scopes g on c.school_id=g.school_id and c.school_year_id=g.school_year_id where c.level_id=l.id and c.learning_context='school' and schoolnet_finance_real.s7a_allowed(g.school_id,g.school_year_id))),'[]'));
end $$;
create function schoolnet_finance_real_rpc.schoolnet_s7a_list(p_school uuid,p_year uuid,p_level bigint,p_limit integer default 30,p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 if not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_year is null or p_level is null or p_limit not between 1 and 100 or p_offset not between 0 and 100000 or p_limit is null or p_offset is null then raise exception 'Filtres invalides' using errcode='22023';end if;
 return jsonb_build_object('total',(select count(*) from schoolnet_finance_real.s7a_tariffs t where (t.school_id,t.school_year_id,t.level_id)=(p_school,p_year,p_level)),
 'rows',coalesce((select jsonb_agg(schoolnet_finance_real.s7a_snapshot(x.id)-'items' order by x.version_number desc) from (select id,version_number from schoolnet_finance_real.s7a_tariffs t where (t.school_id,t.school_year_id,t.level_id)=(p_school,p_year,p_level) order by t.version_number desc limit p_limit offset p_offset) x),'[]'));
end $$;
create function schoolnet_finance_real_rpc.schoolnet_s7a_get(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare t schoolnet_finance_real.s7a_tariffs%rowtype;
begin
 select * into t from schoolnet_finance_real.s7a_tariffs where id=p_id;
 if not found or not schoolnet_finance_real.s7a_allowed(t.school_id,t.school_year_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 return jsonb_build_object('tariff',schoolnet_finance_real.s7a_snapshot(p_id),
 'events',coalesce((select jsonb_agg(to_jsonb(x) order by x.revision desc) from (select revision,action,reason,actor_id,occurred_at from schoolnet_finance_real.s7a_tariff_events where tariff_id=p_id order by revision desc limit 20) x),'[]'));
end $$;
create function schoolnet_finance_real_rpc.schoolnet_s7a_command(p_school uuid,p_year uuid,p_level bigint,p_id uuid,p_operation uuid,p_action text,p_expected_revision integer,p_items jsonb,p_reason text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare y public.school_years%rowtype; t schoolnet_finance_real.s7a_tariffs%rowtype; prior schoolnet_finance_real.s7a_tariffs%rowtype; ev schoolnet_finance_real.s7a_tariff_events%rowtype; canon jsonb; req jsonb; reason text:=btrim(p_reason); next_version integer;
begin
 perform schoolnet_finance_real.require_scope(p_school,p_year);
 y:=schoolnet_finance_real.s7a_scope_lock(p_school,p_year,p_level);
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
revoke all on function schoolnet_finance_real_rpc.schoolnet_s7a_context(),schoolnet_finance_real_rpc.schoolnet_s7a_list(uuid,uuid,bigint,integer,integer),schoolnet_finance_real_rpc.schoolnet_s7a_get(uuid),schoolnet_finance_real_rpc.schoolnet_s7a_command(uuid,uuid,bigint,uuid,uuid,text,integer,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function schoolnet_finance_real_rpc.schoolnet_s7a_context(),schoolnet_finance_real_rpc.schoolnet_s7a_list(uuid,uuid,bigint,integer,integer),schoolnet_finance_real_rpc.schoolnet_s7a_get(uuid),schoolnet_finance_real_rpc.schoolnet_s7a_command(uuid,uuid,bigint,uuid,uuid,text,integer,jsonb,text) to authenticated;

-- Reused B
create table schoolnet_finance_real.s7b_claims (
 id uuid primary key default gen_random_uuid(),
 enrollment_id uuid not null unique,
 enrollment_number text not null,
 student_id uuid not null,
 student_name text not null,
 school_id uuid not null references public.schoolnet_schools(id) on delete restrict,
 school_year_id uuid not null references public.school_years(id) on delete restrict,
 class_id uuid not null,
 class_name text not null,
 level_id bigint not null,
 tariff_id uuid not null references schoolnet_finance_real.s7a_tariffs(id) on delete restrict,
 tariff_version integer not null check(tariff_version>0),
 currency text not null default 'XOF' check(currency='XOF'),
 gross_total bigint not null check(gross_total>0),
 discount_total bigint not null check(discount_total between 0 and gross_total),
 net_total bigint not null check(net_total=gross_total-discount_total),
 operation_id uuid not null unique,
 issued_by uuid not null,
 reason text not null check(char_length(btrim(reason)) between 3 and 500),
 issued_at timestamptz not null default clock_timestamp(),
 unique(student_id,school_year_id)
);
create index s7b_claims_scope on schoolnet_finance_real.s7b_claims(school_id,school_year_id,issued_at desc,id);
create table schoolnet_finance_real.s7b_claim_lines(
 claim_id uuid not null references schoolnet_finance_real.s7b_claims(id) on delete restrict,
 code text not null check(code ~ '^[A-Z][A-Z0-9_-]{1,39}$'),
 label text not null,
 gross bigint not null check(gross>0),
 discount bigint not null check(discount between 0 and gross),
 discount_reason text,
 net bigint not null check(net=gross-discount),
 primary key(claim_id,code)
);
create table schoolnet_finance_real.s7b_installments(
 claim_id uuid not null,
 code text not null,
 due_on date not null,
 amount bigint not null check(amount>0),
 primary key(claim_id,code,due_on),
 foreign key(claim_id,code) references schoolnet_finance_real.s7b_claim_lines(claim_id,code) on delete restrict
);
alter table schoolnet_finance_real.s7b_claims enable row level security;
alter table schoolnet_finance_real.s7b_claim_lines enable row level security;
alter table schoolnet_finance_real.s7b_installments enable row level security;
revoke all on schoolnet_finance_real.s7b_claims,schoolnet_finance_real.s7b_claim_lines,schoolnet_finance_real.s7b_installments from public,anon,authenticated,service_role;

create function schoolnet_finance_real.s7b_official(p_school uuid,p_year uuid,p_enrollment uuid,p_limit int,p_offset int,p_lock boolean)
returns table(enrollment_id uuid,enrollment_number text,student_id uuid,student_name text,class_id uuid,class_name text,level_id bigint)
language plpgsql security definer set search_path=pg_catalog as $$
begin
 if not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if to_regclass('public.student_enrollments') is null then raise exception 'Registre officiel des inscriptions indisponible' using errcode='PT503';end if;
 return query execute
 'select e.id,e.enrollment_number,e.student_id,coalesce(nullif(btrim(p.full_name),''''),''Élève''),c.id,c.name,c.level_id
 from public.student_enrollments e
 join public.classes c on c.id=e.class_id and c.school_id=$1 and c.learning_context=''school'' and c.school_year_id=e.school_year_id
 join public.school_years y on y.id=e.school_year_id and y.is_current
 join public.profiles p on p.id=e.student_id and p.role::text=''student''
 join public.schoolnet_school_student_class_assignments a on (a.school_id,a.school_year_id,a.class_id,a.student_id)=(c.school_id,e.school_year_id,e.class_id,e.student_id) and a.status=''active'' and a.revoked_at is null
 join public.schoolnet_school_memberships m on m.school_id=c.school_id and m.user_id=e.student_id and m.member_role=''student'' and m.status=''active'' and m.revoked_at is null
 where e.school_year_id=$2 and e.status::text=''active'' and ($3 is null or e.id=$3)
 order by e.id limit $4 offset $5' || case when p_lock then ' for share of e,c,y,p,a,m' else '' end
 using p_school,p_year,p_enrollment,p_limit,p_offset;
end $$;

create function schoolnet_finance_real.s7b_snapshot(p_id uuid)
returns jsonb language sql stable security definer set search_path=pg_catalog as $$
 select to_jsonb(c)||jsonb_build_object('items',coalesce((
 select jsonb_agg(jsonb_build_object('code',l.code,'label',l.label,'gross',l.gross,'discount',l.discount,'discount_reason',l.discount_reason,'net',l.net,
 'installments',coalesce((select jsonb_agg(jsonb_build_object('due_on',i.due_on,'amount',i.amount) order by i.due_on) from schoolnet_finance_real.s7b_installments i where (i.claim_id,i.code)=(l.claim_id,l.code)),'[]')) order by l.code)
 from schoolnet_finance_real.s7b_claim_lines l where l.claim_id=c.id),'[]'))
 from schoolnet_finance_real.s7b_claims c where c.id=p_id
$$;
create function schoolnet_finance_real_rpc.schoolnet_s7b_list(p_school uuid,p_year uuid,p_kind text,p_limit int default 30,p_offset int default 0)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare rows jsonb; available boolean:=to_regclass('public.student_enrollments') is not null;
begin
 if not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_year is null or p_kind is null or p_kind not in('eligible','issued') or p_limit is null or p_limit not between 1 and 100 or p_offset is null or p_offset not between 0 and 100000 then raise exception 'Filtres invalides' using errcode='22023';end if;
 if p_kind='eligible' then
  if not available then return jsonb_build_object('registry_available',false,'rows','[]'::jsonb,'has_more',false);end if;
  select coalesce(jsonb_agg(to_jsonb(o)||jsonb_build_object('claim_id',c.id,'tariff_id',t.id,'tariff_version',t.version_number) order by o.enrollment_id),'[]') into rows
  from schoolnet_finance_real.s7b_official(p_school,p_year,null,p_limit+1,p_offset,false) o
  left join schoolnet_finance_real.s7b_claims c on c.enrollment_id=o.enrollment_id and c.school_id=p_school
  left join schoolnet_finance_real.s7a_tariffs t on (t.school_id,t.school_year_id,t.level_id)=(p_school,p_year,o.level_id) and t.state='active';
 else
  select coalesce(jsonb_agg(to_jsonb(c)-'operation_id'-'issued_by'-'reason' order by c.issued_at desc,c.id),'[]') into rows from
  (select * from schoolnet_finance_real.s7b_claims where school_id=p_school and school_year_id=p_year order by issued_at desc,id limit p_limit+1 offset p_offset)c;
 end if;
 return jsonb_build_object('registry_available',available,'rows',case when jsonb_array_length(rows)>p_limit then rows-p_limit else rows end,'has_more',jsonb_array_length(rows)>p_limit);
end $$;

create function schoolnet_finance_real_rpc.schoolnet_s7b_preview(p_school uuid,p_year uuid,p_enrollment uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare o record; t schoolnet_finance_real.s7a_tariffs%rowtype;
begin
 if not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_enrollment is null or p_year is null then raise exception 'Inscription et année requises' using errcode='22023';end if;
 select * into o from schoolnet_finance_real.s7b_official(p_school,p_year,p_enrollment,1,0,false);
 if not found then raise exception 'Inscription officielle non admissible' using errcode='42501';end if;
 if exists(select 1 from schoolnet_finance_real.s7b_claims where enrollment_id=o.enrollment_id or (student_id,school_year_id)=(o.student_id,p_year)) then raise exception 'Créance initiale déjà enregistrée' using errcode='PT409';end if;
 select * into t from schoolnet_finance_real.s7a_tariffs where (school_id,school_year_id,level_id)=(p_school,p_year,o.level_id) and state='active';
 if not found then raise exception 'Aucun barème actif pour ce niveau' using errcode='PT409';end if;
 return jsonb_build_object('enrollment',to_jsonb(o),'tariff',schoolnet_finance_real.s7a_snapshot(t.id)-'created_by'-'updated_by');
end $$;

create function schoolnet_finance_real_rpc.schoolnet_s7b_get(p_school uuid,p_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 if not exists(select 1 from schoolnet_finance_real.s7b_claims c where c.id=p_id and c.school_id=p_school and schoolnet_finance_real.s7a_allowed(c.school_id,c.school_year_id)) then raise exception 'Accès refusé' using errcode='42501';end if;
 return schoolnet_finance_real.s7b_snapshot(p_id)-'operation_id';
end $$;

create function schoolnet_finance_real_rpc.schoolnet_s7b_issue(p_school uuid,p_year uuid,p_enrollment uuid,p_expected_tariff uuid,p_operation uuid,p_reason text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare o record; t schoolnet_finance_real.s7a_tariffs%rowtype; existing schoolnet_finance_real.s7b_claims%rowtype; c schoolnet_finance_real.s7b_claims%rowtype; y public.school_years%rowtype; items jsonb; snap jsonb; item jsonb; inst jsonb; reason_text text:=btrim(p_reason);
begin
 perform schoolnet_finance_real.require_scope(p_school,p_year);
 if not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_year is null or p_enrollment is null or p_expected_tariff is null or p_operation is null or reason_text is null or char_length(reason_text) not between 3 and 500 then raise exception 'Inscription, barème et motif requis' using errcode='22023';end if;
 -- Repeated operation returns only the exact previous result, never creates a second debt.
 select * into existing from schoolnet_finance_real.s7b_claims where operation_id=p_operation and school_id=p_school;
 if found then
  if (existing.enrollment_id,existing.school_year_id,existing.tariff_id,existing.issued_by,existing.reason) is distinct from (p_enrollment,p_year,p_expected_tariff,auth.uid(),reason_text) then raise exception 'Opération déjà utilisée' using errcode='PT409';end if;
  return schoolnet_finance_real.s7b_snapshot(existing.id)-'operation_id';
 end if;
 select * into o from schoolnet_finance_real.s7b_official(p_school,p_year,p_enrollment,1,0,true);
 if not found then raise exception 'Inscription officielle non admissible' using errcode='42501';end if;
 y:=schoolnet_finance_real.s7a_scope_lock(p_school,p_year,o.level_id);
 -- Recheck under the shared 7.A scope lock (including concurrent retries).
 select * into existing from schoolnet_finance_real.s7b_claims where operation_id=p_operation and school_id=p_school;
 if found then
  if (existing.enrollment_id,existing.school_year_id,existing.tariff_id,existing.issued_by,existing.reason) is distinct from (p_enrollment,p_year,p_expected_tariff,auth.uid(),reason_text) then raise exception 'Opération déjà utilisée' using errcode='PT409';end if;
  return schoolnet_finance_real.s7b_snapshot(existing.id)-'operation_id';
 end if;
 if exists(select 1 from schoolnet_finance_real.s7b_claims where enrollment_id=o.enrollment_id or (student_id,school_year_id)=(o.student_id,p_year)) then raise exception 'Créance initiale déjà enregistrée' using errcode='PT409';end if;
 select * into t from schoolnet_finance_real.s7a_tariffs where (school_id,school_year_id,level_id)=(p_school,p_year,o.level_id) and state='active' for share;
 if not found or t.id<>p_expected_tariff then raise exception 'Barème actif modifié ou absent : actualisez' using errcode='PT409';end if;
 items:=schoolnet_finance_real.s7a_normalize(t.items,y.starts_on,y.ends_on);
 if items is distinct from t.items then raise exception 'Barème non canonique' using errcode='PT409';end if;
 snap:=schoolnet_finance_real.s7a_snapshot(t.id);
 begin
  insert into schoolnet_finance_real.s7b_claims(enrollment_id,enrollment_number,student_id,student_name,school_id,school_year_id,class_id,class_name,level_id,tariff_id,tariff_version,gross_total,discount_total,net_total,operation_id,issued_by,reason)
  values(o.enrollment_id,o.enrollment_number,o.student_id,o.student_name,p_school,p_year,o.class_id,o.class_name,o.level_id,t.id,t.version_number,(snap->>'gross_total')::bigint,(snap->>'discount_total')::bigint,(snap->>'net_total')::bigint,p_operation,auth.uid(),reason_text) returning * into c;
 exception when unique_violation then raise exception 'Créance initiale ou opération déjà enregistrée' using errcode='PT409';end;
 for item in select value from jsonb_array_elements(items) loop
  insert into schoolnet_finance_real.s7b_claim_lines(claim_id,code,label,gross,discount,discount_reason,net) values(c.id,item->>'code',item->>'label',(item->>'gross')::bigint,(item->>'discount')::bigint,item->>'discount_reason',(item->>'gross')::bigint-(item->>'discount')::bigint);
  for inst in select value from jsonb_array_elements(item->'installments') loop
   insert into schoolnet_finance_real.s7b_installments(claim_id,code,due_on,amount) values(c.id,item->>'code',(inst->>'due_on')::date,(inst->>'amount')::bigint);
  end loop;
 end loop;
 if (select coalesce(sum(net),0) from schoolnet_finance_real.s7b_claim_lines where claim_id=c.id)<>c.net_total or (select coalesce(sum(amount),0) from schoolnet_finance_real.s7b_installments where claim_id=c.id)<>c.net_total then raise exception 'Incohérence de créance';end if;
 return schoolnet_finance_real.s7b_snapshot(c.id)-'operation_id';
end $$;
revoke all on function schoolnet_finance_real.s7b_official(uuid,uuid,uuid,int,int,boolean),schoolnet_finance_real.s7b_snapshot(uuid) from public,anon,authenticated,service_role;
revoke all on function schoolnet_finance_real_rpc.schoolnet_s7b_list(uuid,uuid,text,int,int),schoolnet_finance_real_rpc.schoolnet_s7b_preview(uuid,uuid,uuid),schoolnet_finance_real_rpc.schoolnet_s7b_get(uuid,uuid),schoolnet_finance_real_rpc.schoolnet_s7b_issue(uuid,uuid,uuid,uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function schoolnet_finance_real_rpc.schoolnet_s7b_list(uuid,uuid,text,int,int),schoolnet_finance_real_rpc.schoolnet_s7b_preview(uuid,uuid,uuid),schoolnet_finance_real_rpc.schoolnet_s7b_get(uuid,uuid),schoolnet_finance_real_rpc.schoolnet_s7b_issue(uuid,uuid,uuid,uuid,uuid,text) to authenticated;

-- Reused C
create table schoolnet_finance_real.s7c_payments(
 id uuid primary key default gen_random_uuid(),
 claim_id uuid not null references schoolnet_finance_real.s7b_claims(id) on delete restrict,
 school_id uuid not null references public.schoolnet_schools(id) on delete restrict,
 operation_id uuid not null unique,
 expected_paid bigint not null check(expected_paid>=0),
 amount bigint not null check(amount>0),
 currency text not null default 'XOF' check(currency='XOF'),
 method text not null check(method in('cash','mobile_money','bank_transfer','cheque')),
 reference text check(reference is null or char_length(reference) between 3 and 120),
 received_on date not null,
 recorded_by uuid not null,
 recorded_at timestamptz not null default clock_timestamp(),
 check(method='cash' or reference is not null),
 unique(id,claim_id)
);
create unique index s7c_reference_once on schoolnet_finance_real.s7c_payments(school_id,method,reference) where reference is not null;
create index s7c_payments_claim on schoolnet_finance_real.s7c_payments(claim_id,recorded_at desc,id);
create table schoolnet_finance_real.s7c_allocations(
 payment_id uuid not null,
 claim_id uuid not null,
 code text not null,
 due_on date not null,
 amount bigint not null check(amount>0),
 primary key(payment_id,code,due_on),
 foreign key(payment_id,claim_id) references schoolnet_finance_real.s7c_payments(id,claim_id) on delete restrict,
 foreign key(claim_id,code,due_on) references schoolnet_finance_real.s7b_installments(claim_id,code,due_on) on delete restrict
);
create index s7c_allocations_installment on schoolnet_finance_real.s7c_allocations(claim_id,code,due_on);
alter table schoolnet_finance_real.s7c_payments enable row level security;
alter table schoolnet_finance_real.s7c_allocations enable row level security;
revoke all on schoolnet_finance_real.s7c_payments,schoolnet_finance_real.s7c_allocations from public,anon,authenticated,service_role;
create function schoolnet_finance_real.s7c_installments(p_claim uuid)
returns table(code text,label text,due_on date,amount bigint,paid bigint,balance bigint)
language sql stable security definer set search_path=pg_catalog as $$
 select i.code,l.label,i.due_on,i.amount,coalesce(a.paid,0)::bigint,(i.amount-coalesce(a.paid,0))::bigint
 from schoolnet_finance_real.s7b_installments i join schoolnet_finance_real.s7b_claim_lines l on (l.claim_id,l.code)=(i.claim_id,i.code)
 left join (select a.code,a.due_on,sum(a.amount) paid from schoolnet_finance_real.s7c_allocations a where a.claim_id=p_claim group by a.code,a.due_on)a on (a.code,a.due_on)=(i.code,i.due_on)
 where i.claim_id=p_claim order by i.due_on,i.code collate "C"
$$;
create function schoolnet_finance_real.s7c_payment_snapshot(p_id uuid)
returns jsonb language sql stable security definer set search_path=pg_catalog as $$
 select to_jsonb(p)-'operation_id'-'expected_paid'-'school_id'||jsonb_build_object('allocations',
 coalesce((select jsonb_agg(jsonb_build_object('code',a.code,'due_on',a.due_on,'amount',a.amount) order by a.due_on,a.code collate "C") from schoolnet_finance_real.s7c_allocations a where a.payment_id=p.id),'[]'))
 from schoolnet_finance_real.s7c_payments p where p.id=p_id
$$;
create function schoolnet_finance_real_rpc.schoolnet_s7c_get(p_school uuid,p_year uuid,p_claim uuid,p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare c schoolnet_finance_real.s7b_claims%rowtype; paid bigint; installments jsonb; payments jsonb;
begin
 if not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 100000 then raise exception 'Pagination invalide' using errcode='22023';end if;
 select * into c from schoolnet_finance_real.s7b_claims where id=p_claim and school_id=p_school and school_year_id=p_year;
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 select coalesce(sum(amount),0)::bigint into paid from schoolnet_finance_real.s7c_payments where claim_id=c.id;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.due_on,x.code collate "C"),'[]') into installments from schoolnet_finance_real.s7c_installments(c.id)x;
 select coalesce(jsonb_agg(schoolnet_finance_real.s7c_payment_snapshot(x.id) order by x.recorded_at desc,x.id),'[]') into payments
 from (select id,recorded_at from schoolnet_finance_real.s7c_payments where claim_id=c.id order by recorded_at desc,id limit p_limit+1 offset p_offset)x;
 return jsonb_build_object('claim',jsonb_build_object('id',c.id,'student_name',c.student_name,'enrollment_number',c.enrollment_number,'class_name',c.class_name,'net_total',c.net_total,'currency',c.currency,'paid_total',paid,'balance',c.net_total-paid,'issued_on',(c.issued_at at time zone 'Africa/Abidjan')::date),'server_date',(current_timestamp at time zone 'Africa/Abidjan')::date,'installments',installments,'payments',case when jsonb_array_length(payments)>p_limit then payments-p_limit else payments end,'has_more',jsonb_array_length(payments)>p_limit);
end $$;
create function schoolnet_finance_real_rpc.schoolnet_s7c_record(p_school uuid,p_year uuid,p_claim uuid,p_amount bigint,p_method text,p_reference text,p_received_on date,p_expected_paid bigint,p_operation uuid,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare c schoolnet_finance_real.s7b_claims%rowtype; p schoolnet_finance_real.s7c_payments%rowtype; paid bigint; ref text:=nullif(upper(btrim(p_reference)),''); outstanding bigint; remaining bigint; applied bigint; inst record;
begin
 perform schoolnet_finance_real.require_scope(p_school,p_year);
 if not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 -- Serialize revocation against a confirmed recording. Historical years remain payable.
 perform 1 from public.schoolnet_school_memberships m join public.schoolnet_schools s on s.id=m.school_id and s.status='active'
 where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null for share of m,s;
 if not found or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_operation is null or p_confirmed is distinct from true or p_expected_paid is null or p_expected_paid<0 or p_amount is null or p_amount<=0 or p_method is null or p_method not in('cash','mobile_money','bank_transfer','cheque') or (ref is not null and (char_length(ref) not between 3 and 120 or ref ~ '[[:cntrl:]]' or ref ~* '^(TEST|REC-TEST|REC-SBX|SBX|SIMULATION)')) or (p_method<>'cash' and ref is null) or p_received_on is null then raise exception 'Paiement, date, mode, référence et confirmation requis' using errcode='22023';end if;
 select * into c from schoolnet_finance_real.s7b_claims where id=p_claim and school_id=p_school and school_year_id=p_year for update;
 if not found or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into p from schoolnet_finance_real.s7c_payments where operation_id=p_operation and school_id=p_school;
 if found then
  if (p.claim_id,p.amount,p.method,p.reference,p.received_on,p.expected_paid,p.recorded_by) is distinct from (p_claim,p_amount,p_method,ref,p_received_on,p_expected_paid,auth.uid()) then raise exception 'Opération déjà utilisée' using errcode='PT409';end if;
  return schoolnet_finance_real.s7c_payment_snapshot(p.id);
 end if;
 if p_received_on<(c.issued_at at time zone 'Africa/Abidjan')::date or p_received_on>(current_timestamp at time zone 'Africa/Abidjan')::date then raise exception 'Date hors période autorisée' using errcode='22023';end if;
 select coalesce(sum(amount),0)::bigint into paid from schoolnet_finance_real.s7c_payments where claim_id=c.id;
 if p_expected_paid<>paid then raise exception 'Solde modifié : actualisez' using errcode='PT409';end if;
 if p_amount>c.net_total-paid then raise exception 'Montant supérieur au reste dû' using errcode='PT409';end if;
 select coalesce(sum(balance),0)::bigint into outstanding from schoolnet_finance_real.s7c_installments(c.id);
 if outstanding<>c.net_total-paid or exists(select 1 from schoolnet_finance_real.s7c_installments(c.id) where balance<0) or exists(select 1 from schoolnet_finance_real.s7c_payments pay where pay.claim_id=c.id and pay.amount<>(select coalesce(sum(a.amount),0) from schoolnet_finance_real.s7c_allocations a where a.payment_id=pay.id)) then raise exception 'Incohérence du compte : opération bloquée' using errcode='PT409';end if;
 begin
  insert into schoolnet_finance_real.s7c_payments(claim_id,school_id,operation_id,expected_paid,amount,method,reference,received_on,recorded_by)
  values(c.id,p_school,p_operation,p_expected_paid,p_amount,p_method,ref,p_received_on,auth.uid()) returning * into p;
 exception when unique_violation then raise exception 'Référence ou opération déjà enregistrée' using errcode='PT409';end;
 remaining:=p_amount;
 for inst in select * from schoolnet_finance_real.s7c_installments(c.id) where balance>0 order by due_on,code collate "C" loop
  exit when remaining=0;
  applied:=least(remaining,inst.balance);
  insert into schoolnet_finance_real.s7c_allocations(payment_id,claim_id,code,due_on,amount) values(p.id,c.id,inst.code,inst.due_on,applied);
  remaining:=remaining-applied;
 end loop;
 if remaining<>0 or (select coalesce(sum(amount),0) from schoolnet_finance_real.s7c_allocations where payment_id=p.id)<>p_amount then raise exception 'Affectation incomplète';end if;
 return schoolnet_finance_real.s7c_payment_snapshot(p.id);
end $$;
revoke all on function schoolnet_finance_real.s7c_installments(uuid),schoolnet_finance_real.s7c_payment_snapshot(uuid) from public,anon,authenticated,service_role;
revoke all on function schoolnet_finance_real_rpc.schoolnet_s7c_get(uuid,uuid,uuid,int,int),schoolnet_finance_real_rpc.schoolnet_s7c_record(uuid,uuid,uuid,bigint,text,text,date,bigint,uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function schoolnet_finance_real_rpc.schoolnet_s7c_get(uuid,uuid,uuid,int,int),schoolnet_finance_real_rpc.schoolnet_s7c_record(uuid,uuid,uuid,bigint,text,text,date,bigint,uuid,boolean) to authenticated;

-- Reused D
create sequence schoolnet_finance_real.s7d_receipt_seq as bigint start with 1 maxvalue 9999999999 no cycle;
revoke all on sequence schoolnet_finance_real.s7d_receipt_seq from public,anon,authenticated,service_role;
create table schoolnet_finance_real.s7d_receipts(
 id uuid primary key default gen_random_uuid(),
 payment_id uuid not null unique references schoolnet_finance_real.s7c_payments(id) on delete restrict,
 receipt_number text not null unique check(receipt_number ~ '^REC-REAL-[0-9]{10}$'),
 snapshot jsonb not null check(jsonb_typeof(snapshot)='object' and snapshot->>'document_mode' is not distinct from 'real'),
 issued_by uuid not null,
 issued_at timestamptz not null,
 renderer_version text not null default 'S7R_PDF_REAL_V1' check(renderer_version='S7R_PDF_REAL_V1'),
 pdf_bytes bytea not null check(octet_length(pdf_bytes) between 500 and 131072),
 sha256 text not null check(sha256 ~ '^[0-9a-f]{64}$' and sha256=encode(extensions.digest(pdf_bytes,'sha256'),'hex'))
);
alter table schoolnet_finance_real.s7d_receipts enable row level security;
revoke all on schoolnet_finance_real.s7d_receipts from public,anon,authenticated,service_role;

create function schoolnet_finance_real.s7d_pdf_text(p_x int,p_y int,p_size int,p_bold boolean,p_color text,p_text text)
returns text language plpgsql immutable set search_path=pg_catalog as $$
declare t text:=normalize(p_text,NFC); h text;
begin
 if t is null or char_length(t)>180 or t ~ '[[:cntrl:]]' or p_color not in('0.08 0.15 0.28','1 1 1','0.14 0.33 0.65','0.45 0.25 0.06') then raise exception 'Texte PDF invalide' using errcode='22023';end if;
 begin h:=encode(convert_to(t,'WIN1252'),'hex');exception when untranslatable_character or character_not_in_repertoire then raise exception 'Caractère non pris en charge dans le reçu' using errcode='22023';end;
 return p_color||' rg BT /'||case when p_bold then 'FB' else 'FR' end||' '||p_size||' Tf 1 0 0 1 '||p_x||' '||p_y||' Tm <'||h||'> Tj ET'||chr(10);
end $$;
create function schoolnet_finance_real.s7d_wrap(p_text text,p_width int default 54)
returns text[] language plpgsql immutable set search_path=pg_catalog as $$
declare t text:=normalize(p_text,NFC);out_lines text[]:='{}';n int;last_space int;
begin
 if t is null or char_length(t)>600 or p_width not between 20 and 60 or t ~ '[[:cntrl:]]' then raise exception 'Libellé PDF invalide' using errcode='22023';end if;
 while char_length(t)>p_width loop
  last_space:=strpos(reverse(left(t,p_width)),' ');n:=case when last_space>0 and last_space<p_width/2 then p_width-last_space+1 else p_width end;
  out_lines:=array_append(out_lines,rtrim(left(t,n)));t:=ltrim(substr(t,n+1));
 end loop;
 return array_append(out_lines,t);
end $$;
create function schoolnet_finance_real.s7d_money(n bigint)
returns text language sql immutable set search_path=pg_catalog as $$ select replace(to_char(n,'FM999,999,999,999,990'),',',' ')||' FCFA' $$;
create function schoolnet_finance_real.s7d_render(p_number text,p_snapshot jsonb)
returns bytea language plpgsql immutable set search_path=pg_catalog as $$
declare lines text[]:='{}'; fee jsonb; ops text; objects text[]; kids text:='';doc text:=E'%PDF-1.4\n%SCHOOLNET\n';offsets int[]:='{}';xref int;pages int;pg int;i int;j int;idx int;amount bigint;navy text:='0.08 0.15 0.28';blue text:='0.14 0.33 0.65';white text:='1 1 1';amber text:='0.45 0.25 0.06';
begin
 amount:=(p_snapshot->>'amount')::bigint;
 if p_number !~ '^REC-REAL-[0-9]{10}$' or p_snapshot->>'document_mode' is distinct from 'real' or amount<=0 or p_snapshot->>'currency'<>'XOF' or jsonb_typeof(p_snapshot->'fees')<>'array' or jsonb_array_length(p_snapshot->'fees') not between 1 and 20 then raise exception 'Source PDF invalide' using errcode='22023';end if;
 lines:=lines||schoolnet_finance_real.s7d_wrap('Établissement : '||(p_snapshot->>'school_name')||' ('||(p_snapshot->>'school_code')||')');
 lines:=lines||schoolnet_finance_real.s7d_wrap('Année scolaire : '||(p_snapshot->>'school_year'));
 lines:=lines||schoolnet_finance_real.s7d_wrap('Élève : '||(p_snapshot->>'student_name'));
 lines:=lines||schoolnet_finance_real.s7d_wrap('Inscription : '||(p_snapshot->>'enrollment_number'));
 lines:=lines||schoolnet_finance_real.s7d_wrap('Classe : '||(p_snapshot->>'class_name'));
 lines:=lines||ARRAY['','DÉTAIL DE L''ENCAISSEMENT'];
 lines:=lines||schoolnet_finance_real.s7d_wrap('Mode : '||(p_snapshot->>'method_label'));
 lines:=lines||schoolnet_finance_real.s7d_wrap('Date de réception : '||(p_snapshot->>'received_on'));
 lines:=lines||schoolnet_finance_real.s7d_wrap('Référence : '||coalesce(p_snapshot->>'reference','Non renseignée'));
 lines:=lines||schoolnet_finance_real.s7d_wrap('Transaction interne : '||(p_snapshot->>'payment_id'));
 lines:=lines||schoolnet_finance_real.s7d_wrap('Émis le : '||(p_snapshot->>'issued_on')||' (UTC)');
 lines:=lines||schoolnet_finance_real.s7d_wrap('Émis par : '||(p_snapshot->>'issuer_name'));
 lines:=lines||ARRAY['','IMPUTATION DU VERSEMENT PAR FRAIS'];
 for fee in select value from jsonb_array_elements(p_snapshot->'fees') loop
  lines:=lines||schoolnet_finance_real.s7d_wrap((fee->>'code')||' - '||(fee->>'label')||' : '||schoolnet_finance_real.s7d_money((fee->>'amount')::bigint));
 end loop;
 lines:=lines||schoolnet_finance_real.s7d_wrap('Fonction du signataire : '||(p_snapshot->>'signer_title'))||ARRAY['','Signature manuscrite du responsable :','','____________________________________________','', 'Reçu interne d’un encaissement déclaré.','Document interne sans valeur fiscale.'];
 pages:=ceil(cardinality(lines)::numeric/35)::int;
 if pages<1 or pages>8 then raise exception 'Document trop long' using errcode='22023';end if;
 for pg in 1..pages loop kids:=kids||' '||(5+(pg-1)*2)||' 0 R';end loop;
 objects:=ARRAY['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Count '||pages||' /Kids ['||kids||' ] >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>'];
 for pg in 1..pages loop
  ops:=E'0.08 0.15 0.28 rg 0 750 595 92 re f\n';
  ops:=ops||schoolnet_finance_real.s7d_pdf_text(42,810,13,true,white,'SCHOOLNET');
  ops:=ops||schoolnet_finance_real.s7d_pdf_text(42,779,20,true,white,'Reçu interne SCHOOLNET');
  ops:=ops||schoolnet_finance_real.s7d_pdf_text(42,757,11,true,white,p_number);
  ops:=ops||E'0.96 0.93 0.86 rg 42 711 511 25 re f\n';
  ops:=ops||schoolnet_finance_real.s7d_pdf_text(53,720,10,true,amber,'REÇU INTERNE - À SIGNER PAR LE RESPONSABLE');
  ops:=ops||E'0.91 0.95 0.99 rg 42 668 511 35 re f\n';
  ops:=ops||schoolnet_finance_real.s7d_pdf_text(53,679,16,true,blue,'Montant encaissé : '||schoolnet_finance_real.s7d_money(amount));
  for j in 1..35 loop
   idx:=(pg-1)*35+j;exit when idx>cardinality(lines);
   if lines[idx]<>'' then ops:=ops||schoolnet_finance_real.s7d_pdf_text(51,647-(j-1)*16,10,lines[idx] in('DÉTAIL DE L''ENCAISSEMENT','IMPUTATION DU VERSEMENT PAR FRAIS'),navy,lines[idx]);end if;
  end loop;
  ops:=ops||E'0.82 0.87 0.93 RG 0.7 w 42 68 m 553 68 l S\n';
  ops:=ops||schoolnet_finance_real.s7d_pdf_text(42,48,9,false,navy,p_number||'  |  Page '||pg||' / '||pages);
  ops:=ops||schoolnet_finance_real.s7d_pdf_text(42,32,8,false,navy,'Reçu interne SCHOOLNET - sans portée fiscale.');
  objects:=array_append(objects,'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /FR 3 0 R /FB 4 0 R >> >> /Contents '||(6+(pg-1)*2)||' 0 R >>');
  objects:=array_append(objects,'<< /Length '||octet_length(ops)||' >>'||E'\nstream\n'||ops||'endstream');
 end loop;
 for i in 1..cardinality(objects) loop
  offsets:=array_append(offsets,octet_length(doc));doc:=doc||i||E' 0 obj\n'||objects[i]||E'\nendobj\n';
 end loop;
 xref:=octet_length(doc);doc:=doc||E'xref\n0 '||(cardinality(objects)+1)||E'\n0000000000 65535 f \n';
 for i in 1..cardinality(offsets) loop doc:=doc||lpad(offsets[i]::text,10,'0')||E' 00000 n \n';end loop;
 doc:=doc||E'trailer\n<< /Size '||(cardinality(objects)+1)||E' /Root 1 0 R >>\nstartxref\n'||xref||E'\n%%EOF\n';
 return convert_to(doc,'UTF8');
end $$;
create function schoolnet_finance_real.s7d_source(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid,p_lock boolean)
returns schoolnet_finance_real.s7c_payments language plpgsql security definer set search_path=pg_catalog as $$
declare p schoolnet_finance_real.s7c_payments%rowtype;
begin
 if not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_lock then
  perform 1 from public.schoolnet_school_memberships m join public.schoolnet_schools s on s.id=m.school_id and s.status='active'
  where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null for share of m,s;
  if not found or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
  select pay.* into p from schoolnet_finance_real.s7c_payments pay join schoolnet_finance_real.s7b_claims c on c.id=pay.claim_id
  where pay.id=p_payment and pay.claim_id=p_claim and pay.school_id=p_school and c.school_id=p_school and c.school_year_id=p_year for update of pay;
 else
  select pay.* into p from schoolnet_finance_real.s7c_payments pay join schoolnet_finance_real.s7b_claims c on c.id=pay.claim_id
  where pay.id=p_payment and pay.claim_id=p_claim and pay.school_id=p_school and c.school_id=p_school and c.school_year_id=p_year;
 end if;
 if not found or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 return p;
end $$;
create function schoolnet_finance_real.s7d_meta(p_id uuid)
returns jsonb language sql stable security definer set search_path=pg_catalog as $$
 select jsonb_build_object('id',r.id,'payment_id',r.payment_id,'receipt_number',r.receipt_number,'issued_at',r.issued_at,'renderer_version',r.renderer_version,'size_bytes',octet_length(r.pdf_bytes),'sha256',r.sha256)
 from schoolnet_finance_real.s7d_receipts r where id=p_id
$$;
create function schoolnet_finance_real_rpc.schoolnet_s7d_get(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare payment schoolnet_finance_real.s7c_payments%rowtype; rid uuid;
begin
 payment:=schoolnet_finance_real.s7d_source(p_school,p_year,p_claim,p_payment,false);
 select id into rid from schoolnet_finance_real.s7d_receipts where payment_id=payment.id;
 return jsonb_build_object('receipt',schoolnet_finance_real.s7d_meta(rid));
end $$;
create function schoolnet_finance_real_rpc.schoolnet_s7d_issue(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare pay schoolnet_finance_real.s7c_payments%rowtype; c schoolnet_finance_real.s7b_claims%rowtype;r schoolnet_finance_real.s7d_receipts%rowtype; snap jsonb; fees jsonb; seq_no bigint; number text; pdf bytea; issued timestamptz:=clock_timestamp(); school_name text;school_code text;year_name text;issuer text;
begin
 perform schoolnet_finance_real.require_scope(p_school,p_year);
 pay:=schoolnet_finance_real.s7d_source(p_school,p_year,p_claim,p_payment,true);
 if p_confirmed is distinct from true then raise exception 'Confirmation requise' using errcode='22023';end if;
 select * into r from schoolnet_finance_real.s7d_receipts where payment_id=pay.id;
 if found then return schoolnet_finance_real.s7d_meta(r.id);end if;
 select * into strict c from schoolnet_finance_real.s7b_claims where id=pay.claim_id;
 select name,code into strict school_name,school_code from public.schoolnet_schools where id=p_school;
 select name into strict year_name from public.school_years where id=p_year;
 select coalesce(nullif(btrim(full_name),''),'Responsable habilité') into strict issuer from public.profiles where id=auth.uid();
 select coalesce(jsonb_agg(to_jsonb(x) order by x.code collate "C"),'[]') into fees from (
 select a.code,l.label,sum(a.amount)::bigint amount from schoolnet_finance_real.s7c_allocations a join schoolnet_finance_real.s7b_claim_lines l on (l.claim_id,l.code)=(a.claim_id,a.code)
 where a.payment_id=pay.id and a.claim_id=c.id group by a.code,l.label)x;
 if (select coalesce(sum((v->>'amount')::bigint),0) from jsonb_array_elements(fees) a(v))<>pay.amount or jsonb_array_length(fees) not between 1 and 20 then raise exception 'Imputation incohérente : reçu bloqué' using errcode='PT409';end if;
 snap:=jsonb_build_object('school_id',p_school,'school_name',school_name,'school_code',school_code,'school_year_id',p_year,'school_year',year_name,'claim_id',c.id,'student_name',c.student_name,'enrollment_number',c.enrollment_number,'class_name',c.class_name,'payment_id',pay.id,'amount',pay.amount,'currency',pay.currency,'method_label',case pay.method when 'cash' then 'Espèces' when 'mobile_money' then 'Mobile Money' when 'bank_transfer' then 'Virement' when 'cheque' then 'Chèque encaissé' end,'reference',pay.reference,'received_on',to_char(pay.received_on,'DD/MM/YYYY'),'issued_on',to_char(issued at time zone 'UTC','DD/MM/YYYY HH24:MI:SS'),'issuer_name',issuer,'fees',fees);
 snap:=snap||jsonb_build_object('document_mode','real','signer_title',(select btrim(signer_title) from schoolnet_finance_real.scopes where school_id=p_school and school_year_id=p_year and enabled),'approval_reference',(select approval_reference from schoolnet_finance_real.scopes where school_id=p_school and school_year_id=p_year and enabled));
 seq_no:=nextval('schoolnet_finance_real.s7d_receipt_seq');number:='REC-REAL-'||lpad(seq_no::text,10,'0');
 pdf:=schoolnet_finance_real.s7d_render(number,snap);
 insert into schoolnet_finance_real.s7d_receipts(payment_id,receipt_number,snapshot,issued_by,issued_at,pdf_bytes,sha256)
 values(pay.id,number,snap,auth.uid(),issued,pdf,encode(extensions.digest(pdf,'sha256'),'hex')) returning * into r;
 return schoolnet_finance_real.s7d_meta(r.id);
end $$;
create function schoolnet_finance_real_rpc.schoolnet_s7d_download(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare pay schoolnet_finance_real.s7c_payments%rowtype;r schoolnet_finance_real.s7d_receipts%rowtype;
begin
 pay:=schoolnet_finance_real.s7d_source(p_school,p_year,p_claim,p_payment,false);
 select * into r from schoolnet_finance_real.s7d_receipts where payment_id=pay.id;
 if not found then raise exception 'Reçu non émis' using errcode='PT409';end if;
 if encode(extensions.digest(r.pdf_bytes,'sha256'),'hex')<>r.sha256 then raise exception 'Intégrité du document non confirmée' using errcode='PT409';end if;
 return schoolnet_finance_real.s7d_meta(r.id)||jsonb_build_object('content_type','application/pdf','pdf_base64',encode(r.pdf_bytes,'base64'));
end $$;
revoke all on function schoolnet_finance_real.s7d_pdf_text(int,int,int,boolean,text,text),schoolnet_finance_real.s7d_wrap(text,int),schoolnet_finance_real.s7d_money(bigint),schoolnet_finance_real.s7d_render(text,jsonb),schoolnet_finance_real.s7d_source(uuid,uuid,uuid,uuid,boolean),schoolnet_finance_real.s7d_meta(uuid) from public,anon,authenticated,service_role;
revoke all on function schoolnet_finance_real_rpc.schoolnet_s7d_get(uuid,uuid,uuid,uuid),schoolnet_finance_real_rpc.schoolnet_s7d_issue(uuid,uuid,uuid,uuid,boolean),schoolnet_finance_real_rpc.schoolnet_s7d_download(uuid,uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function schoolnet_finance_real_rpc.schoolnet_s7d_get(uuid,uuid,uuid,uuid),schoolnet_finance_real_rpc.schoolnet_s7d_issue(uuid,uuid,uuid,uuid,boolean),schoolnet_finance_real_rpc.schoolnet_s7d_download(uuid,uuid,uuid,uuid) to authenticated;

-- Reused E
create function schoolnet_finance_real_rpc.schoolnet_s7e_dashboard(p_school uuid,p_year uuid,p_status text default 'all',p_search text default '',p_limit int default 30,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare today date:=(current_timestamp at time zone 'Africa/Abidjan')::date;
 result jsonb; bad boolean; term text:=btrim(p_search);
begin
 if auth.uid() is null or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_year is null or not exists(select 1 from public.school_years where id=p_year) or p_status is null or p_status not in('all','outstanding','overdue','settled') or term is null or char_length(term)>80 or term ~ '[[:cntrl:]]' or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 100000 then raise exception 'Filtres de suivi invalides' using errcode='22023';end if;
 with claims as materialized (
  select id,student_name,enrollment_number,class_name,issued_at,gross_total,discount_total,net_total
  from schoolnet_finance_real.s7b_claims where school_id=p_school and school_year_id=p_year
 ), pay as materialized (
  select p.id,p.claim_id,p.school_id,p.amount,p.method,p.received_on,(r.payment_id is not null) has_receipt
  from claims c join schoolnet_finance_real.s7c_payments p on p.claim_id=c.id
  left join schoolnet_finance_real.s7d_receipts r on r.payment_id=p.id
 ), alloc as materialized (
  select a.payment_id,a.claim_id,a.code,a.due_on,a.amount from pay p join schoolnet_finance_real.s7c_allocations a on a.payment_id=p.id
 ), pay_check as (
  select p.id,p.claim_id,p.school_id,p.amount,p.method,p.received_on,p.has_receipt,coalesce(sum(a.amount),0) allocated
  from pay p left join alloc a on a.payment_id=p.id group by p.id,p.claim_id,p.school_id,p.amount,p.method,p.received_on,p.has_receipt
 ), pay_totals as (
  select claim_id,sum(amount) paid,count(*) payment_count,count(*) filter(where has_receipt) receipt_count,
   bool_or(amount<>allocated or school_id<>p_school or received_on>today) bad_payment
  from pay_check group by claim_id
 ), alloc_inst as (
  select claim_id,code,due_on,sum(amount) paid from alloc group by claim_id,code,due_on
 ), inst as (
  select i.claim_id,i.code,i.due_on,i.amount,coalesce(a.paid,0) paid,i.amount-coalesce(a.paid,0) balance
  from claims c join schoolnet_finance_real.s7b_installments i on i.claim_id=c.id
  left join alloc_inst a on (a.claim_id,a.code,a.due_on)=(i.claim_id,i.code,i.due_on)
 ), inst_totals as (
  select claim_id,sum(amount) scheduled,sum(paid) allocated,
   coalesce(sum(balance) filter(where due_on<today),0) overdue,
   coalesce(sum(balance) filter(where due_on=today),0) due_today,
   coalesce(sum(balance) filter(where due_on>today),0) future,
   min(due_on) filter(where balance>0) first_unpaid_due_on,bool_or(balance<0) bad_installment
  from inst group by claim_id
 ), line_totals as (
  select l.claim_id,sum(l.gross) gross,sum(l.discount) discount,sum(l.net) net
  from claims c join schoolnet_finance_real.s7b_claim_lines l on l.claim_id=c.id group by l.claim_id
 ), accounts as materialized (
  select c.id,c.student_name,c.enrollment_number,c.class_name,c.issued_at,c.gross_total,c.discount_total,c.net_total,
   coalesce(p.paid,0) paid,c.net_total-coalesce(p.paid,0) balance,
   coalesce(i.overdue,0) overdue,coalesce(i.due_today,0) due_today,coalesce(i.future,0) future,
   coalesce(p.payment_count,0) payment_count,coalesce(p.receipt_count,0) receipt_count,i.first_unpaid_due_on,
   (coalesce(p.bad_payment,false) or coalesce(i.bad_installment,false) or coalesce(p.paid,0)>c.net_total
    or coalesce(i.scheduled,0)<>c.net_total or coalesce(i.allocated,0)<>coalesce(p.paid,0)
    or l.gross is distinct from c.gross_total::numeric or l.discount is distinct from c.discount_total::numeric or l.net is distinct from c.net_total::numeric) inconsistent
  from claims c left join pay_totals p on p.claim_id=c.id left join inst_totals i on i.claim_id=c.id left join line_totals l on l.claim_id=c.id
 ), totals as (
  select count(*) claim_count,count(*) filter(where balance=0) settled_count,count(*) filter(where balance>0) outstanding_count,
    count(*) filter(where overdue>0) overdue_count,count(*) filter(where balance>0 and overdue=0) outstanding_not_overdue_count,
    coalesce(sum(gross_total),0) gross,coalesce(sum(discount_total),0) discounts,coalesce(sum(net_total),0) net,
    coalesce(sum(paid),0) paid,coalesce(sum(balance),0) balance,coalesce(sum(overdue),0) overdue,
    coalesce(sum(due_today),0) due_today,coalesce(sum(future),0) future,coalesce(sum(payment_count),0) payment_count,
    coalesce(sum(receipt_count),0) receipt_count,coalesce(bool_or(inconsistent),false) inconsistent
  from accounts
 ), modes as (
  select m.method,coalesce(sum(p.amount),0) amount,count(p.id) payment_count from
  (values('cash'),('mobile_money'),('bank_transfer'),('cheque')) m(method)
  left join pay p on p.method=m.method group by m.method
 ), filtered as materialized (
  select * from accounts where (p_status='all' or (p_status='outstanding' and balance>0) or (p_status='overdue' and overdue>0) or (p_status='settled' and balance=0))
   and (term='' or strpos(lower(student_name),lower(term))>0 or strpos(lower(enrollment_number),lower(term))>0 or strpos(lower(class_name),lower(term))>0)
 ), page as (
  select * from filtered order by overdue desc,balance desc,id limit p_limit offset p_offset
 )
 select t.inconsistent,jsonb_build_object('school_id',p_school,'school_year_id',p_year,'server_date',today,'currency','XOF',
  'registry_available',to_regclass('public.student_enrollments') is not null,
  'totals',to_jsonb(t)-'inconsistent',
  'modes',(select jsonb_agg(to_jsonb(m) order by m.method) from modes m),
  'filtered_count',(select count(*) from filtered),
  'has_more',(select count(*) from filtered)>p_offset+p_limit,
  'rows',coalesce((select jsonb_agg(to_jsonb(r)-'inconsistent'-'issued_at' order by r.overdue desc,r.balance desc,r.id) from page r),'[]'::jsonb)
 ) into bad,result from totals t;
 if bad then raise exception 'Incohérence financière : suivi indisponible' using errcode='PT409';end if;
 return result;
end $$;
revoke all on function schoolnet_finance_real_rpc.schoolnet_s7e_dashboard(uuid,uuid,text,text,int,int) from public,anon,authenticated,service_role;
grant execute on function schoolnet_finance_real_rpc.schoolnet_s7e_dashboard(uuid,uuid,text,text,int,int) to authenticated;

-- Reused F
create table schoolnet_finance_real.s7f_reversals(
 payment_id uuid primary key,
 claim_id uuid not null,
 operation_id uuid not null unique,
 amount bigint not null check(amount>0),
 expected_paid bigint not null check(expected_paid>=amount),
 reason text not null check(reason=btrim(reason) and char_length(reason) between 10 and 500 and reason !~ '[[:cntrl:]]'),
 reversed_by uuid not null,
 reversed_at timestamptz not null default clock_timestamp(),
 foreign key(payment_id,claim_id) references schoolnet_finance_real.s7c_payments(id,claim_id) on delete restrict
);
create index s7f_reversals_claim on schoolnet_finance_real.s7f_reversals(claim_id);
alter table schoolnet_finance_real.s7f_reversals enable row level security;
revoke all on schoolnet_finance_real.s7f_reversals from public,anon,authenticated,service_role;
alter table schoolnet_finance_real.s7c_payments add column replaces_payment_id uuid unique references schoolnet_finance_real.s7c_payments(id);
alter table schoolnet_finance_real.s7c_payments add constraint s7f_no_self_replacement check(replaces_payment_id is null or replaces_payment_id<>id);
drop index schoolnet_finance_real.s7c_reference_once;
create unique index s7c_reference_once on schoolnet_finance_real.s7c_payments(school_id,method,reference) where reference is not null and replaces_payment_id is null;

create or replace function schoolnet_finance_real.s7c_installments(p_claim uuid)
returns table(code text,label text,due_on date,amount bigint,paid bigint,balance bigint)
language sql stable security definer set search_path=pg_catalog as $$
 select i.code,l.label,i.due_on,i.amount,coalesce(a.paid,0)::bigint,(i.amount-coalesce(a.paid,0))::bigint
 from schoolnet_finance_real.s7b_installments i join schoolnet_finance_real.s7b_claim_lines l on (l.claim_id,l.code)=(i.claim_id,i.code)
 left join (select a.code,a.due_on,sum(a.amount) paid from schoolnet_finance_real.s7c_allocations a
 where a.claim_id=p_claim and not exists(select 1 from schoolnet_finance_real.s7f_reversals r where r.payment_id=a.payment_id)
 group by a.code,a.due_on)a on (a.code,a.due_on)=(i.code,i.due_on)
 where i.claim_id=p_claim order by i.due_on,i.code collate "C"
$$;
create function schoolnet_finance_real.s7f_active_paid(p_claim uuid)
returns bigint language sql stable security definer set search_path=pg_catalog as $$
 select coalesce(sum(p.amount),0)::bigint from schoolnet_finance_real.s7c_payments p where p.claim_id=p_claim
 and not exists(select 1 from schoolnet_finance_real.s7f_reversals r where r.payment_id=p.id)
$$;
create function schoolnet_finance_real.s7f_account_ok(p_claim uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select exists(select 1 from schoolnet_finance_real.s7b_claims c where c.id=p_claim
 and schoolnet_finance_real.s7f_active_paid(c.id)<=c.net_total
 and (select coalesce(sum(i.amount),0) from schoolnet_finance_real.s7c_installments(c.id)i)=c.net_total
 and (select coalesce(sum(i.paid),0) from schoolnet_finance_real.s7c_installments(c.id)i)=schoolnet_finance_real.s7f_active_paid(c.id)
 and not exists(select 1 from schoolnet_finance_real.s7c_installments(c.id)i where i.balance<0)
 and not exists(select 1 from schoolnet_finance_real.s7c_payments p
  left join schoolnet_finance_real.s7f_reversals r on r.payment_id=p.id
  left join schoolnet_finance_real.s7c_payments old on old.id=p.replaces_payment_id
  left join schoolnet_finance_real.s7f_reversals prev on prev.payment_id=old.id
  where p.claim_id=c.id and (p.school_id<>c.school_id or p.amount<>(select coalesce(sum(a.amount),0) from schoolnet_finance_real.s7c_allocations a where a.payment_id=p.id)
  or (r.payment_id is not null and (r.amount<>p.amount or r.reversed_at<p.recorded_at))
  or (p.replaces_payment_id is not null and (prev.payment_id is null or (old.school_id,old.claim_id,old.method,old.reference) is distinct from (p.school_id,p.claim_id,p.method,p.reference) or p.recorded_at<prev.reversed_at))
  )))
$$;
create or replace function schoolnet_finance_real.s7c_payment_snapshot(p_id uuid)
returns jsonb language sql stable security definer set search_path=pg_catalog as $$
 select to_jsonb(p)-'operation_id'-'expected_paid'-'school_id'||jsonb_build_object('allocations',
 coalesce((select jsonb_agg(jsonb_build_object('code',a.code,'due_on',a.due_on,'amount',a.amount) order by a.due_on,a.code collate "C") from schoolnet_finance_real.s7c_allocations a where a.payment_id=p.id),'[]'),
 'replacement_id',child.id,
 'reversal',case when r.payment_id is null then null else jsonb_build_object('payment_id',r.payment_id,'amount',r.amount,'reason',r.reason,'reversed_by',r.reversed_by,'reversed_at',r.reversed_at,'receipt_number',rec.receipt_number) end)
 from schoolnet_finance_real.s7c_payments p
 left join schoolnet_finance_real.s7f_reversals r on r.payment_id=p.id
 left join schoolnet_finance_real.s7d_receipts rec on rec.payment_id=p.id
 left join schoolnet_finance_real.s7c_payments child on child.replaces_payment_id=p.id
 where p.id=p_id
$$;
create function schoolnet_finance_real.s7f_guard(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid)
returns schoolnet_finance_real.s7c_payments language plpgsql security definer set search_path=pg_catalog as $$
declare p schoolnet_finance_real.s7c_payments%rowtype;
begin
 if auth.uid() is null or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 perform 1 from public.schoolnet_school_memberships m join public.schoolnet_schools s on s.id=m.school_id and s.status='active'
 where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null for share of m,s;
 if not found or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 perform 1 from schoolnet_finance_real.s7b_claims where id=p_claim and school_id=p_school and school_year_id=p_year for update;
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into p from schoolnet_finance_real.s7c_payments where id=p_payment and claim_id=p_claim and school_id=p_school for update;
 if not found or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if not schoolnet_finance_real.s7f_account_ok(p_claim) then raise exception 'Compte incohérent : correction bloquée' using errcode='PT409';end if;
 return p;
end $$;
create function schoolnet_finance_real_rpc.schoolnet_s7f_reverse(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid,p_expected_paid bigint,p_operation uuid,p_reason text,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare p schoolnet_finance_real.s7c_payments%rowtype;r schoolnet_finance_real.s7f_reversals%rowtype;reason_text text:=btrim(p_reason);paid bigint;
begin
 perform schoolnet_finance_real.require_scope(p_school,p_year);
 p:=schoolnet_finance_real.s7f_guard(p_school,p_year,p_claim,p_payment);
 if p_operation is null or p_confirmed is distinct from true or p_expected_paid is null or p_expected_paid<0 or reason_text is null or char_length(reason_text) not between 10 and 500 or reason_text ~ '[[:cntrl:]]' then raise exception 'Motif détaillé et confirmation requis' using errcode='22023';end if;
 select * into r from schoolnet_finance_real.s7f_reversals where payment_id=p.id;
 if found then
  if (r.operation_id,r.reason,r.expected_paid,r.reversed_by) is distinct from (p_operation,reason_text,p_expected_paid,auth.uid()) then raise exception 'Encaissement déjà contre-passé' using errcode='PT409';end if;
  return schoolnet_finance_real.s7c_payment_snapshot(p.id);
 end if;
 paid:=schoolnet_finance_real.s7f_active_paid(p_claim);
 if paid<>p_expected_paid or paid<p.amount then raise exception 'Solde modifié : actualisez' using errcode='PT409';end if;
 begin
  insert into schoolnet_finance_real.s7f_reversals(payment_id,claim_id,operation_id,amount,expected_paid,reason,reversed_by) values(p.id,p.claim_id,p_operation,p.amount,paid,reason_text,auth.uid());
 exception when unique_violation then raise exception 'Opération déjà utilisée' using errcode='PT409';end;
 if not schoolnet_finance_real.s7f_account_ok(p_claim) or schoolnet_finance_real.s7f_active_paid(p_claim)<>paid-p.amount then raise exception 'Contre-écriture incohérente' using errcode='PT409';end if;
 return schoolnet_finance_real.s7c_payment_snapshot(p.id);
end $$;
create function schoolnet_finance_real_rpc.schoolnet_s7f_replace(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid,p_amount bigint,p_received_on date,p_expected_paid bigint,p_operation uuid,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare old schoolnet_finance_real.s7c_payments%rowtype;p schoolnet_finance_real.s7c_payments%rowtype;c schoolnet_finance_real.s7b_claims%rowtype;paid bigint;remaining bigint;applied bigint;inst record;
begin
 perform schoolnet_finance_real.require_scope(p_school,p_year);
 old:=schoolnet_finance_real.s7f_guard(p_school,p_year,p_claim,p_payment);
 if p_operation is null or p_confirmed is distinct from true or p_amount is null or p_amount<=0 or p_received_on is null or p_expected_paid is null or p_expected_paid<0 then raise exception 'Montant, date et confirmation requis' using errcode='22023';end if;
 if not exists(select 1 from schoolnet_finance_real.s7f_reversals where payment_id=old.id) then raise exception 'Encaissement non contre-passé' using errcode='PT409';end if;
 select * into p from schoolnet_finance_real.s7c_payments where operation_id=p_operation and school_id=p_school;
 if found then
  if (p.replaces_payment_id,p.claim_id,p.amount,p.received_on,p.expected_paid,p.recorded_by) is distinct from (old.id,p_claim,p_amount,p_received_on,p_expected_paid,auth.uid()) or exists(select 1 from schoolnet_finance_real.s7f_reversals where payment_id=p.id) then raise exception 'Opération déjà utilisée' using errcode='PT409';end if;
  return schoolnet_finance_real.s7c_payment_snapshot(p.id);
 end if;
 if exists(select 1 from schoolnet_finance_real.s7c_payments where replaces_payment_id=old.id) then raise exception 'Remplacement déjà enregistré' using errcode='PT409';end if;
 select * into strict c from schoolnet_finance_real.s7b_claims where id=p_claim;
 if p_received_on<(c.issued_at at time zone 'Africa/Abidjan')::date or p_received_on>(current_timestamp at time zone 'Africa/Abidjan')::date then raise exception 'Date hors période autorisée' using errcode='22023';end if;
 paid:=schoolnet_finance_real.s7f_active_paid(p_claim);
 if paid<>p_expected_paid or p_amount>c.net_total-paid then raise exception 'Solde modifié ou montant trop élevé' using errcode='PT409';end if;
 begin
  insert into schoolnet_finance_real.s7c_payments(claim_id,school_id,operation_id,expected_paid,amount,method,reference,received_on,recorded_by,replaces_payment_id)
  values(c.id,p_school,p_operation,paid,p_amount,old.method,old.reference,p_received_on,auth.uid(),old.id) returning * into p;
 exception when unique_violation then raise exception 'Remplacement ou opération déjà enregistré' using errcode='PT409';end;
 remaining:=p_amount;
 for inst in select * from schoolnet_finance_real.s7c_installments(c.id) where balance>0 order by due_on,code collate "C" loop
  exit when remaining=0;applied:=least(remaining,inst.balance);
  insert into schoolnet_finance_real.s7c_allocations(payment_id,claim_id,code,due_on,amount) values(p.id,c.id,inst.code,inst.due_on,applied);
  remaining:=remaining-applied;
 end loop;
 if remaining<>0 or not schoolnet_finance_real.s7f_account_ok(c.id) or schoolnet_finance_real.s7f_active_paid(c.id)<>paid+p_amount then raise exception 'Imputation incohérente' using errcode='PT409';end if;
 return schoolnet_finance_real.s7c_payment_snapshot(p.id);
end $$;
revoke all on function schoolnet_finance_real.s7f_active_paid(uuid),schoolnet_finance_real.s7f_account_ok(uuid),schoolnet_finance_real.s7f_guard(uuid,uuid,uuid,uuid) from public,anon,authenticated,service_role;
revoke all on function schoolnet_finance_real_rpc.schoolnet_s7f_reverse(uuid,uuid,uuid,uuid,bigint,uuid,text,boolean),schoolnet_finance_real_rpc.schoolnet_s7f_replace(uuid,uuid,uuid,uuid,bigint,date,bigint,uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function schoolnet_finance_real_rpc.schoolnet_s7f_reverse(uuid,uuid,uuid,uuid,bigint,uuid,text,boolean),schoolnet_finance_real_rpc.schoolnet_s7f_replace(uuid,uuid,uuid,uuid,bigint,date,bigint,uuid,boolean) to authenticated;

create or replace function schoolnet_finance_real_rpc.schoolnet_s7c_get(p_school uuid,p_year uuid,p_claim uuid,p_limit int default 20,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare c schoolnet_finance_real.s7b_claims%rowtype; paid bigint; installments jsonb; payments jsonb;
begin
 if not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 100000 then raise exception 'Pagination invalide' using errcode='22023';end if;
 select * into c from schoolnet_finance_real.s7b_claims where id=p_claim and school_id=p_school and school_year_id=p_year;
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 if not schoolnet_finance_real.s7f_account_ok(c.id) then raise exception 'Incohérence du compte' using errcode='PT409';end if;
 paid:=schoolnet_finance_real.s7f_active_paid(c.id);
 select coalesce(jsonb_agg(to_jsonb(x) order by x.due_on,x.code collate "C"),'[]') into installments from schoolnet_finance_real.s7c_installments(c.id)x;
 select coalesce(jsonb_agg(schoolnet_finance_real.s7c_payment_snapshot(x.id) order by x.recorded_at desc,x.id),'[]') into payments
 from (select id,recorded_at from schoolnet_finance_real.s7c_payments where claim_id=c.id order by recorded_at desc,id limit p_limit+1 offset p_offset)x;
 return jsonb_build_object('claim',jsonb_build_object('id',c.id,'student_name',c.student_name,'enrollment_number',c.enrollment_number,'class_name',c.class_name,'net_total',c.net_total,'currency',c.currency,'paid_total',paid,'balance',c.net_total-paid,'issued_on',(c.issued_at at time zone 'Africa/Abidjan')::date),'server_date',(current_timestamp at time zone 'Africa/Abidjan')::date,'installments',installments,'payments',case when jsonb_array_length(payments)>p_limit then payments-p_limit else payments end,'has_more',jsonb_array_length(payments)>p_limit);
end $$;
create or replace function schoolnet_finance_real_rpc.schoolnet_s7c_record(p_school uuid,p_year uuid,p_claim uuid,p_amount bigint,p_method text,p_reference text,p_received_on date,p_expected_paid bigint,p_operation uuid,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare c schoolnet_finance_real.s7b_claims%rowtype; p schoolnet_finance_real.s7c_payments%rowtype; paid bigint; ref text:=nullif(upper(btrim(p_reference)),''); outstanding bigint; remaining bigint; applied bigint; inst record;
begin
 perform schoolnet_finance_real.require_scope(p_school,p_year);
 if not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 -- Serialize revocation against a confirmed recording. Historical years remain payable.
 perform 1 from public.schoolnet_school_memberships m join public.schoolnet_schools s on s.id=m.school_id and s.status='active'
 where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null for share of m,s;
 if not found or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_operation is null or p_confirmed is distinct from true or p_expected_paid is null or p_expected_paid<0 or p_amount is null or p_amount<=0 or p_method is null or p_method not in('cash','mobile_money','bank_transfer','cheque') or (ref is not null and (char_length(ref) not between 3 and 120 or ref ~ '[[:cntrl:]]' or ref ~* '^(TEST|REC-TEST|REC-SBX|SBX|SIMULATION)')) or (p_method<>'cash' and ref is null) or p_received_on is null then raise exception 'Paiement, date, mode, référence et confirmation requis' using errcode='22023';end if;
 select * into c from schoolnet_finance_real.s7b_claims where id=p_claim and school_id=p_school and school_year_id=p_year for update;
 if not found or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into p from schoolnet_finance_real.s7c_payments where operation_id=p_operation and school_id=p_school;
 if found then
  if p.replaces_payment_id is not null or exists(select 1 from schoolnet_finance_real.s7f_reversals where payment_id=p.id) then raise exception 'Opération corrigée : actualisez' using errcode='PT409';end if;
  if (p.claim_id,p.amount,p.method,p.reference,p.received_on,p.expected_paid,p.recorded_by) is distinct from (p_claim,p_amount,p_method,ref,p_received_on,p_expected_paid,auth.uid()) then raise exception 'Opération déjà utilisée' using errcode='PT409';end if;
  return schoolnet_finance_real.s7c_payment_snapshot(p.id);
 end if;
 if p_received_on<(c.issued_at at time zone 'Africa/Abidjan')::date or p_received_on>(current_timestamp at time zone 'Africa/Abidjan')::date then raise exception 'Date hors période autorisée' using errcode='22023';end if;
 if not schoolnet_finance_real.s7f_account_ok(c.id) then raise exception 'Incohérence du compte' using errcode='PT409';end if;
 paid:=schoolnet_finance_real.s7f_active_paid(c.id);
 if p_expected_paid<>paid then raise exception 'Solde modifié : actualisez' using errcode='PT409';end if;
 if p_amount>c.net_total-paid then raise exception 'Montant supérieur au reste dû' using errcode='PT409';end if;
 select coalesce(sum(balance),0)::bigint into outstanding from schoolnet_finance_real.s7c_installments(c.id);
 if outstanding<>c.net_total-paid or exists(select 1 from schoolnet_finance_real.s7c_installments(c.id) where balance<0) or exists(select 1 from schoolnet_finance_real.s7c_payments pay where pay.claim_id=c.id and pay.amount<>(select coalesce(sum(a.amount),0) from schoolnet_finance_real.s7c_allocations a where a.payment_id=pay.id)) then raise exception 'Incohérence du compte : opération bloquée' using errcode='PT409';end if;
 begin
  insert into schoolnet_finance_real.s7c_payments(claim_id,school_id,operation_id,expected_paid,amount,method,reference,received_on,recorded_by)
  values(c.id,p_school,p_operation,p_expected_paid,p_amount,p_method,ref,p_received_on,auth.uid()) returning * into p;
 exception when unique_violation then raise exception 'Référence ou opération déjà enregistrée' using errcode='PT409';end;
 remaining:=p_amount;
 for inst in select * from schoolnet_finance_real.s7c_installments(c.id) where balance>0 order by due_on,code collate "C" loop
  exit when remaining=0;
  applied:=least(remaining,inst.balance);
  insert into schoolnet_finance_real.s7c_allocations(payment_id,claim_id,code,due_on,amount) values(p.id,c.id,inst.code,inst.due_on,applied);
  remaining:=remaining-applied;
 end loop;
 if remaining<>0 or not schoolnet_finance_real.s7f_account_ok(c.id) or (select coalesce(sum(amount),0) from schoolnet_finance_real.s7c_allocations where payment_id=p.id)<>p_amount then raise exception 'Affectation incomplète';end if;
 return schoolnet_finance_real.s7c_payment_snapshot(p.id);
end $$;
create or replace function schoolnet_finance_real.s7d_source(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid,p_lock boolean)
returns schoolnet_finance_real.s7c_payments language plpgsql security definer set search_path=pg_catalog as $$
declare p schoolnet_finance_real.s7c_payments%rowtype;
begin
 if not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_lock then
  perform 1 from public.schoolnet_school_memberships m join public.schoolnet_schools s on s.id=m.school_id and s.status='active'
  where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null for share of m,s;
  if not found or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
  select pay.* into p from schoolnet_finance_real.s7c_payments pay join schoolnet_finance_real.s7b_claims c on c.id=pay.claim_id
  where pay.id=p_payment and pay.claim_id=p_claim and pay.school_id=p_school and c.school_id=p_school and c.school_year_id=p_year for update of pay;
 else
  select pay.* into p from schoolnet_finance_real.s7c_payments pay join schoolnet_finance_real.s7b_claims c on c.id=pay.claim_id
  where pay.id=p_payment and pay.claim_id=p_claim and pay.school_id=p_school and c.school_id=p_school and c.school_year_id=p_year;
 end if;
 if not found or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if exists(select 1 from schoolnet_finance_real.s7f_reversals r where r.payment_id=p.id) then raise exception 'Reçu historique annulé : document non utilisable' using errcode='PT409';end if;
 return p;
end $$;
create or replace function schoolnet_finance_real_rpc.schoolnet_s7e_dashboard(p_school uuid,p_year uuid,p_status text default 'all',p_search text default '',p_limit int default 30,p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare today date:=(current_timestamp at time zone 'Africa/Abidjan')::date;
 result jsonb; bad boolean; term text:=btrim(p_search);
begin
 if auth.uid() is null or not schoolnet_finance_real.s7a_allowed(p_school,p_year) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_year is null or not exists(select 1 from public.school_years where id=p_year) or p_status is null or p_status not in('all','outstanding','overdue','settled') or term is null or char_length(term)>80 or term ~ '[[:cntrl:]]' or p_limit is null or p_limit not between 1 and 50 or p_offset is null or p_offset not between 0 and 100000 then raise exception 'Filtres de suivi invalides' using errcode='22023';end if;
 with claims as materialized (
  select id,student_name,enrollment_number,class_name,issued_at,gross_total,discount_total,net_total
  from schoolnet_finance_real.s7b_claims where school_id=p_school and school_year_id=p_year
 ), pay as materialized (
  select p.id,p.claim_id,p.school_id,p.amount,p.method,p.received_on,(r.payment_id is not null) has_receipt,(rev.payment_id is not null) reversed,rev.amount reversed_amount,
   ((rev.payment_id is not null and rev.reversed_at<p.recorded_at) or
    (p.replaces_payment_id is not null and (prev.payment_id is null or (old.school_id,old.claim_id,old.method,old.reference) is distinct from (p.school_id,p.claim_id,p.method,p.reference) or p.recorded_at<prev.reversed_at))) invalid_chain
  from claims c join schoolnet_finance_real.s7c_payments p on p.claim_id=c.id
  left join schoolnet_finance_real.s7d_receipts r on r.payment_id=p.id
  left join schoolnet_finance_real.s7f_reversals rev on rev.payment_id=p.id
  left join schoolnet_finance_real.s7c_payments old on old.id=p.replaces_payment_id
  left join schoolnet_finance_real.s7f_reversals prev on prev.payment_id=old.id
 ), alloc as materialized (
  select a.payment_id,a.claim_id,a.code,a.due_on,a.amount from pay p join schoolnet_finance_real.s7c_allocations a on a.payment_id=p.id
 ), pay_check as (
  select p.id,p.claim_id,p.school_id,p.amount,p.method,p.received_on,p.has_receipt,p.reversed,p.reversed_amount,p.invalid_chain,coalesce(sum(a.amount),0) allocated
  from pay p left join alloc a on a.payment_id=p.id group by p.id,p.claim_id,p.school_id,p.amount,p.method,p.received_on,p.has_receipt,p.reversed,p.reversed_amount,p.invalid_chain
 ), pay_totals as (
  select claim_id,coalesce(sum(amount) filter(where not reversed),0) paid,count(*) filter(where not reversed) payment_count,count(*) filter(where has_receipt and not reversed) receipt_count,
   count(*) filter(where reversed) reversal_count,coalesce(sum(amount) filter(where reversed),0) reversed_amount,count(*) filter(where has_receipt and reversed) reversed_receipt_count,
   bool_or(amount<>allocated or school_id<>p_school or received_on>today or (reversed and reversed_amount<>amount) or invalid_chain) bad_payment
  from pay_check group by claim_id
 ), alloc_inst as (
  select a.claim_id,a.code,a.due_on,sum(a.amount) paid from alloc a join pay p on p.id=a.payment_id and not p.reversed group by a.claim_id,a.code,a.due_on
 ), inst as (
  select i.claim_id,i.code,i.due_on,i.amount,coalesce(a.paid,0) paid,i.amount-coalesce(a.paid,0) balance
  from claims c join schoolnet_finance_real.s7b_installments i on i.claim_id=c.id
  left join alloc_inst a on (a.claim_id,a.code,a.due_on)=(i.claim_id,i.code,i.due_on)
 ), inst_totals as (
  select claim_id,sum(amount) scheduled,sum(paid) allocated,
   coalesce(sum(balance) filter(where due_on<today),0) overdue,
   coalesce(sum(balance) filter(where due_on=today),0) due_today,
   coalesce(sum(balance) filter(where due_on>today),0) future,
   min(due_on) filter(where balance>0) first_unpaid_due_on,bool_or(balance<0) bad_installment
  from inst group by claim_id
 ), line_totals as (
  select l.claim_id,sum(l.gross) gross,sum(l.discount) discount,sum(l.net) net
  from claims c join schoolnet_finance_real.s7b_claim_lines l on l.claim_id=c.id group by l.claim_id
 ), accounts as materialized (
  select c.id,c.student_name,c.enrollment_number,c.class_name,c.issued_at,c.gross_total,c.discount_total,c.net_total,
   coalesce(p.paid,0) paid,c.net_total-coalesce(p.paid,0) balance,
   coalesce(i.overdue,0) overdue,coalesce(i.due_today,0) due_today,coalesce(i.future,0) future,
   coalesce(p.payment_count,0) payment_count,coalesce(p.receipt_count,0) receipt_count,coalesce(p.reversal_count,0) reversal_count,coalesce(p.reversed_amount,0) reversed_amount,coalesce(p.reversed_receipt_count,0) reversed_receipt_count,i.first_unpaid_due_on,
   (coalesce(p.bad_payment,false) or coalesce(i.bad_installment,false) or coalesce(p.paid,0)>c.net_total
    or coalesce(i.scheduled,0)<>c.net_total or coalesce(i.allocated,0)<>coalesce(p.paid,0)
    or l.gross is distinct from c.gross_total::numeric or l.discount is distinct from c.discount_total::numeric or l.net is distinct from c.net_total::numeric) inconsistent
  from claims c left join pay_totals p on p.claim_id=c.id left join inst_totals i on i.claim_id=c.id left join line_totals l on l.claim_id=c.id
 ), totals as (
  select count(*) claim_count,count(*) filter(where balance=0) settled_count,count(*) filter(where balance>0) outstanding_count,
    count(*) filter(where overdue>0) overdue_count,count(*) filter(where balance>0 and overdue=0) outstanding_not_overdue_count,
    coalesce(sum(gross_total),0) gross,coalesce(sum(discount_total),0) discounts,coalesce(sum(net_total),0) net,
    coalesce(sum(paid),0) paid,coalesce(sum(balance),0) balance,coalesce(sum(overdue),0) overdue,
    coalesce(sum(due_today),0) due_today,coalesce(sum(future),0) future,coalesce(sum(payment_count),0) payment_count,
    coalesce(sum(receipt_count),0) receipt_count,coalesce(sum(reversal_count),0) reversal_count,coalesce(sum(reversed_amount),0) reversed_amount,coalesce(sum(reversed_receipt_count),0) reversed_receipt_count,coalesce(bool_or(inconsistent),false) inconsistent
  from accounts
 ), modes as (
  select m.method,coalesce(sum(p.amount),0) amount,count(p.id) payment_count from
  (values('cash'),('mobile_money'),('bank_transfer'),('cheque')) m(method)
  left join pay p on p.method=m.method and not p.reversed group by m.method
 ), filtered as materialized (
  select * from accounts where (p_status='all' or (p_status='outstanding' and balance>0) or (p_status='overdue' and overdue>0) or (p_status='settled' and balance=0))
   and (term='' or strpos(lower(student_name),lower(term))>0 or strpos(lower(enrollment_number),lower(term))>0 or strpos(lower(class_name),lower(term))>0)
 ), page as (
  select * from filtered order by overdue desc,balance desc,id limit p_limit offset p_offset
 )
 select t.inconsistent,jsonb_build_object('school_id',p_school,'school_year_id',p_year,'server_date',today,'currency','XOF',
  'registry_available',to_regclass('public.student_enrollments') is not null,
  'totals',to_jsonb(t)-'inconsistent',
  'modes',(select jsonb_agg(to_jsonb(m) order by m.method) from modes m),
  'filtered_count',(select count(*) from filtered),
  'has_more',(select count(*) from filtered)>p_offset+p_limit,
  'rows',coalesce((select jsonb_agg(to_jsonb(r)-'inconsistent'-'issued_at' order by r.overdue desc,r.balance desc,r.id) from page r),'[]'::jsonb)
 ) into bad,result from totals t;
 if bad then raise exception 'Incohérence financière : suivi indisponible' using errcode='PT409';end if;
 return result;
end $$;

create or replace function schoolnet_finance_real_rpc.schoolnet_s7d_get(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare payment schoolnet_finance_real.s7c_payments%rowtype; rid uuid;
begin
 payment:=schoolnet_finance_real.s7d_source(p_school,p_year,p_claim,p_payment,true);
 select id into rid from schoolnet_finance_real.s7d_receipts where payment_id=payment.id;
 return jsonb_build_object('receipt',schoolnet_finance_real.s7d_meta(rid));
end $$;

create or replace function schoolnet_finance_real_rpc.schoolnet_s7d_download(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare pay schoolnet_finance_real.s7c_payments%rowtype;r schoolnet_finance_real.s7d_receipts%rowtype;
begin
 pay:=schoolnet_finance_real.s7d_source(p_school,p_year,p_claim,p_payment,true);
 select * into r from schoolnet_finance_real.s7d_receipts where payment_id=pay.id;
 if not found then raise exception 'Reçu non émis' using errcode='PT409';end if;
 if encode(extensions.digest(r.pdf_bytes,'sha256'),'hex')<>r.sha256 then raise exception 'Intégrité du document non confirmée' using errcode='PT409';end if;
 return schoolnet_finance_real.s7d_meta(r.id)||jsonb_build_object('content_type','application/pdf','pdf_base64',encode(r.pdf_bytes,'base64'));
end $$;

alter table schoolnet_finance_real.s7c_payments add constraint real_payment_reference_not_test check(reference is null or reference !~* '^(TEST|REC-TEST|REC-SBX|SBX|SIMULATION)');
alter table schoolnet_finance_real.s7b_claim_lines add constraint real_fee_not_test check(code !~* '^(TEST|SBX|SPECIMEN|SIMULATION)' and label !~* '(^|[^[:alnum:]])(TEST|SBX|SPECIMEN|SPÉCIMEN|SIMULATION)([^[:alnum:]]|$)');
alter table schoolnet_finance_real.s7d_receipts add constraint real_snapshot_mode check(snapshot->>'document_mode' is not distinct from 'real');
create function public.schoolnet_real_s7a_command(p_school uuid,p_year uuid,p_level bigint,p_id uuid,p_operation uuid,p_action text,p_expected_revision integer,p_items jsonb,p_reason text) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7a_command(p_school,p_year,p_level,p_id,p_operation,p_action,p_expected_revision,p_items,p_reason) $$;
revoke all on function public.schoolnet_real_s7a_command(uuid,uuid,bigint,uuid,uuid,text,integer,jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7a_command(uuid,uuid,bigint,uuid,uuid,text,integer,jsonb,text) to authenticated;
create function public.schoolnet_real_s7a_context() returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7a_context() $$;
revoke all on function public.schoolnet_real_s7a_context() from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7a_context() to authenticated;
create function public.schoolnet_real_s7a_get(p_id uuid) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7a_get(p_id) $$;
revoke all on function public.schoolnet_real_s7a_get(uuid) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7a_get(uuid) to authenticated;
create function public.schoolnet_real_s7a_list(p_school uuid,p_year uuid,p_level bigint,p_limit integer default 30,p_offset integer default 0) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7a_list(p_school,p_year,p_level,p_limit,p_offset) $$;
revoke all on function public.schoolnet_real_s7a_list(uuid,uuid,bigint,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7a_list(uuid,uuid,bigint,integer,integer) to authenticated;
create function public.schoolnet_real_s7b_get(p_school uuid,p_id uuid) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7b_get(p_school,p_id) $$;
revoke all on function public.schoolnet_real_s7b_get(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7b_get(uuid,uuid) to authenticated;
create function public.schoolnet_real_s7b_issue(p_school uuid,p_year uuid,p_enrollment uuid,p_expected_tariff uuid,p_operation uuid,p_reason text) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7b_issue(p_school,p_year,p_enrollment,p_expected_tariff,p_operation,p_reason) $$;
revoke all on function public.schoolnet_real_s7b_issue(uuid,uuid,uuid,uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7b_issue(uuid,uuid,uuid,uuid,uuid,text) to authenticated;
create function public.schoolnet_real_s7b_list(p_school uuid,p_year uuid,p_kind text,p_limit int default 30,p_offset int default 0) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7b_list(p_school,p_year,p_kind,p_limit,p_offset) $$;
revoke all on function public.schoolnet_real_s7b_list(uuid,uuid,text,int,int) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7b_list(uuid,uuid,text,int,int) to authenticated;
create function public.schoolnet_real_s7b_preview(p_school uuid,p_year uuid,p_enrollment uuid) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7b_preview(p_school,p_year,p_enrollment) $$;
revoke all on function public.schoolnet_real_s7b_preview(uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7b_preview(uuid,uuid,uuid) to authenticated;
create function public.schoolnet_real_s7c_get(p_school uuid,p_year uuid,p_claim uuid,p_limit int default 20,p_offset int default 0) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7c_get(p_school,p_year,p_claim,p_limit,p_offset) $$;
revoke all on function public.schoolnet_real_s7c_get(uuid,uuid,uuid,int,int) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7c_get(uuid,uuid,uuid,int,int) to authenticated;
create function public.schoolnet_real_s7c_record(p_school uuid,p_year uuid,p_claim uuid,p_amount bigint,p_method text,p_reference text,p_received_on date,p_expected_paid bigint,p_operation uuid,p_confirmed boolean) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7c_record(p_school,p_year,p_claim,p_amount,p_method,p_reference,p_received_on,p_expected_paid,p_operation,p_confirmed) $$;
revoke all on function public.schoolnet_real_s7c_record(uuid,uuid,uuid,bigint,text,text,date,bigint,uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7c_record(uuid,uuid,uuid,bigint,text,text,date,bigint,uuid,boolean) to authenticated;
create function public.schoolnet_real_s7d_download(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7d_download(p_school,p_year,p_claim,p_payment) $$;
revoke all on function public.schoolnet_real_s7d_download(uuid,uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7d_download(uuid,uuid,uuid,uuid) to authenticated;
create function public.schoolnet_real_s7d_get(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7d_get(p_school,p_year,p_claim,p_payment) $$;
revoke all on function public.schoolnet_real_s7d_get(uuid,uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7d_get(uuid,uuid,uuid,uuid) to authenticated;
create function public.schoolnet_real_s7d_issue(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid,p_confirmed boolean) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7d_issue(p_school,p_year,p_claim,p_payment,p_confirmed) $$;
revoke all on function public.schoolnet_real_s7d_issue(uuid,uuid,uuid,uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7d_issue(uuid,uuid,uuid,uuid,boolean) to authenticated;
create function public.schoolnet_real_s7e_dashboard(p_school uuid,p_year uuid,p_status text default 'all',p_search text default '',p_limit int default 30,p_offset int default 0) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7e_dashboard(p_school,p_year,p_status,p_search,p_limit,p_offset) $$;
revoke all on function public.schoolnet_real_s7e_dashboard(uuid,uuid,text,text,int,int) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7e_dashboard(uuid,uuid,text,text,int,int) to authenticated;
create function public.schoolnet_real_s7f_replace(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid,p_amount bigint,p_received_on date,p_expected_paid bigint,p_operation uuid,p_confirmed boolean) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7f_replace(p_school,p_year,p_claim,p_payment,p_amount,p_received_on,p_expected_paid,p_operation,p_confirmed) $$;
revoke all on function public.schoolnet_real_s7f_replace(uuid,uuid,uuid,uuid,bigint,date,bigint,uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7f_replace(uuid,uuid,uuid,uuid,bigint,date,bigint,uuid,boolean) to authenticated;
create function public.schoolnet_real_s7f_reverse(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid,p_expected_paid bigint,p_operation uuid,p_reason text,p_confirmed boolean) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_finance_real_rpc.schoolnet_s7f_reverse(p_school,p_year,p_claim,p_payment,p_expected_paid,p_operation,p_reason,p_confirmed) $$;
revoke all on function public.schoolnet_real_s7f_reverse(uuid,uuid,uuid,uuid,bigint,uuid,text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_real_s7f_reverse(uuid,uuid,uuid,uuid,bigint,uuid,text,boolean) to authenticated;
-- Enforce private schema permissions even for functions added or replaced late in the reuse.
revoke all on all tables in schema schoolnet_finance_real from public,anon,authenticated,service_role;
revoke all on all sequences in schema schoolnet_finance_real from public,anon,authenticated,service_role;
revoke all on all functions in schema schoolnet_finance_real from public,anon,authenticated,service_role;
revoke all on all functions in schema schoolnet_finance_real_rpc from public,anon,service_role;
-- No scopes or business data seeded.
do $postflight$
begin
 if (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='schoolnet_finance_real' and c.relkind='r' and c.relrowsecurity)<>10 then raise exception 'Real private tables/RLS mismatch';end if;
 if (select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname like 'schoolnet_real_s7%')<>16 then raise exception 'Real RPC mismatch';end if;
 if exists(select 1 from schoolnet_finance_real.scopes) then raise exception 'No real activation permitted';end if;
end $postflight$;

commit;
