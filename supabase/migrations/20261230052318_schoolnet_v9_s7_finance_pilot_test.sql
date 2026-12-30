begin;
-- SCHOOLNET 7.I — staged pilot TEST only; no production activation or data seeding.
-- Requires 7.A–7.F already installed. Never apply without separate authorization.
-- TEST-only migration is intentionally incompatible with an existing operational ledger.
do $preflight$
begin
 if exists(select 1 from schoolnet_private.s7a_tariffs)
 or exists(select 1 from schoolnet_private.s7a_tariff_events)
 or exists(select 1 from schoolnet_private.s7b_claims)
 or exists(select 1 from schoolnet_private.s7b_claim_lines)
 or exists(select 1 from schoolnet_private.s7b_installments)
 or exists(select 1 from schoolnet_private.s7c_payments)
 or exists(select 1 from schoolnet_private.s7c_allocations)
 or exists(select 1 from schoolnet_private.s7d_receipts)
 or exists(select 1 from schoolnet_private.s7f_reversals) then
  raise exception 'TEST pilot requires an empty financial ledger; stop';
 end if;
end $preflight$;
create table schoolnet_private.s7i_pilots (
 school_id uuid primary key references public.schoolnet_schools(id) on delete restrict,
 school_year_id uuid not null references public.school_years(id) on delete restrict,
 class_id uuid not null references public.classes(id) on delete restrict,
 enabled boolean not null default false,
 purpose text not null default 'TEST' check(purpose='TEST'),
 reason text not null check(char_length(btrim(reason)) between 10 and 500),
 created_at timestamptz not null default clock_timestamp()
);
-- At most one enabled establishment; scope cannot be edited or removed after creation.
create unique index s7i_one_enabled_pilot on schoolnet_private.s7i_pilots((true)) where enabled;
create function schoolnet_private.s7i_scope_integrity()
returns trigger language plpgsql security definer set search_path=pg_catalog as $$
begin
 if TG_OP='DELETE' then raise exception 'Le périmètre de recette reste historisé' using errcode='22023';end if;
 if TG_OP='UPDATE' and (new.school_id,new.school_year_id,new.class_id,new.purpose,new.created_at) is distinct from (old.school_id,old.school_year_id,old.class_id,old.purpose,old.created_at) then raise exception 'Le périmètre TEST ne peut être réaffecté' using errcode='22023';end if;
 if not exists(select 1 from public.classes c join public.school_years y on y.id=c.school_year_id join public.schoolnet_schools s on s.id=c.school_id where c.id=new.class_id and c.school_year_id=new.school_year_id and c.school_id=new.school_id and c.learning_context='school' and (not new.enabled or (y.is_current and s.status='active'))) then raise exception 'Périmètre scolaire TEST invalide' using errcode='22023';end if;
 return new;
end $$;
revoke all on function schoolnet_private.s7i_scope_integrity() from public,anon,authenticated,service_role;
create trigger s7i_scope_integrity before insert or update or delete on schoolnet_private.s7i_pilots for each row execute function schoolnet_private.s7i_scope_integrity();
alter table schoolnet_private.s7i_pilots enable row level security;
revoke all on schoolnet_private.s7i_pilots from public,anon,authenticated,service_role;
create sequence schoolnet_private.s7i_receipt_seq as bigint start with 1 maxvalue 9999999999 no cycle;
revoke all on sequence schoolnet_private.s7i_receipt_seq from public,anon,authenticated,service_role;

-- No row seeded. No non-pilot school can be reached, even with a manipulated client or JWT.
create or replace function schoolnet_private.s7a_allowed(p_school uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select coalesce(schoolnet_private.s6a_actor_role()='school_admin' and exists(
 select 1 from schoolnet_private.s7i_pilots g
 join public.school_years y on y.id=g.school_year_id and y.is_current
 join public.classes c on c.id=g.class_id and c.school_id=g.school_id and c.school_year_id=g.school_year_id and c.learning_context='school'
 join public.schoolnet_school_memberships m on m.school_id=g.school_id and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null
 join public.schoolnet_schools s on s.id=g.school_id and s.status='active'
 where g.school_id=p_school and g.enabled and g.purpose='TEST'),false)
$$;
-- Serialize pilot revocation with all six write entry points. A revocation waits for in-flight
-- transactions holding the shared row lock; no new financial write can start afterwards.
create function schoolnet_private.s7i_lock(p_school uuid,p_year uuid)
returns void language plpgsql security definer set search_path=pg_catalog as $$
begin
 if not schoolnet_private.s7a_allowed(p_school) then raise exception 'Pilote financier TEST fermé' using errcode='42501';end if;
 perform 1 from schoolnet_private.s7i_pilots g where g.school_id=p_school and g.school_year_id=p_year and g.enabled and g.purpose='TEST' for share of g;
 if not found or not schoolnet_private.s7a_allowed(p_school) then raise exception 'Pilote financier TEST fermé' using errcode='42501';end if;
end $$;
revoke all on function schoolnet_private.s7a_allowed(uuid),schoolnet_private.s7i_lock(uuid,uuid) from public,anon,authenticated,service_role;
-- The context is deliberately scoped to the one permitted establishment, year and level.
create or replace function public.schoolnet_s7a_context()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 if not exists(select 1 from schoolnet_private.s7i_pilots p where schoolnet_private.s7a_allowed(p.school_id)) then raise exception 'Pilote financier TEST fermé' using errcode='42501';end if;
 return jsonb_build_object('schools',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'code',s.code) order by s.name) from public.schoolnet_schools s where schoolnet_private.s7a_allowed(s.id)),'[]'),
 'years',coalesce((select jsonb_agg(jsonb_build_object('id',y.id,'name',y.name,'starts_on',y.starts_on,'ends_on',y.ends_on,'is_current',y.is_current) order by y.starts_on desc) from public.school_years y where exists(select 1 from schoolnet_private.s7i_pilots p where p.school_year_id=y.id and schoolnet_private.s7a_allowed(p.school_id))),'[]'),
 'levels',coalesce((select jsonb_agg(jsonb_build_object('id',l.id,'name',l.name) order by l.order_index,l.id) from public.levels l where exists(select 1 from schoolnet_private.s7i_pilots p join public.classes c on c.id=p.class_id where c.level_id=l.id and schoolnet_private.s7a_allowed(p.school_id))),'[]'));
end $$;
create or replace function schoolnet_private.s7b_official(p_school uuid,p_year uuid,p_enrollment uuid,p_limit int,p_offset int,p_lock boolean)
returns table(enrollment_id uuid,enrollment_number text,student_id uuid,student_name text,class_id uuid,class_name text,level_id bigint)
language plpgsql security definer set search_path=pg_catalog as $$
begin
 if not schoolnet_private.s7a_allowed(p_school) then raise exception 'Accès refusé' using errcode='42501';end if;
 if to_regclass('public.student_enrollments') is null then raise exception 'Registre officiel des inscriptions indisponible' using errcode='PT503';end if;
 return query execute
 'select e.id,e.enrollment_number,e.student_id,coalesce(nullif(btrim(p.full_name),''''),''Élève''),c.id,c.name,c.level_id
 from public.student_enrollments e
 join public.classes c on c.id=e.class_id and c.school_id=$1 and c.learning_context=''school'' and c.school_year_id=e.school_year_id
 join public.school_years y on y.id=e.school_year_id and y.is_current
 join public.profiles p on p.id=e.student_id and p.role::text=''student''
 join public.schoolnet_school_student_class_assignments a on (a.school_id,a.school_year_id,a.class_id,a.student_id)=(c.school_id,e.school_year_id,e.class_id,e.student_id) and a.status=''active'' and a.revoked_at is null
 join public.schoolnet_school_memberships m on m.school_id=c.school_id and m.user_id=e.student_id and m.member_role=''student'' and m.status=''active'' and m.revoked_at is null
 where e.school_year_id=$2 and exists(select 1 from schoolnet_private.s7i_pilots g where g.school_id=$1 and g.school_year_id=$2 and g.class_id=c.id and g.enabled) and e.status::text=''active'' and ($3 is null or e.id=$3)
 order by e.id limit $4 offset $5' || case when p_lock then ' for share of e,c,y,p,a,m' else '' end
 using p_school,p_year,p_enrollment,p_limit,p_offset;
end $$;
create or replace function public.schoolnet_s7a_command(p_school uuid,p_year uuid,p_level bigint,p_id uuid,p_operation uuid,p_action text,p_expected_revision integer,p_items jsonb,p_reason text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare y public.school_years%rowtype; t schoolnet_private.s7a_tariffs%rowtype; prior schoolnet_private.s7a_tariffs%rowtype; ev schoolnet_private.s7a_tariff_events%rowtype; canon jsonb; req jsonb; reason text:=btrim(p_reason); next_version integer;
begin
 perform schoolnet_private.s7i_lock(p_school,p_year);
 if not exists(select 1 from schoolnet_private.s7i_pilots g join public.classes c on c.id=g.class_id where g.school_id=p_school and g.school_year_id=p_year and c.level_id=p_level and g.enabled) then raise exception 'Niveau hors pilote TEST' using errcode='42501';end if;
 y:=schoolnet_private.s7a_scope_lock(p_school,p_year,p_level);
 if p_id is null or p_operation is null or p_action is null or p_action not in('create','edit','publish','discard') or p_expected_revision is null or p_expected_revision<0 or reason is null or char_length(reason) not between 3 and 500 then raise exception 'Commande et motif requis' using errcode='22023';end if;
 if p_action in('create','edit') then canon:=schoolnet_private.s7a_normalize(p_items,y.starts_on,y.ends_on);
  if exists(select 1 from jsonb_array_elements(canon) v where left(v->>'code',5)<>'TEST_' or left(v->>'label',5)<>'TEST ') then raise exception 'Les frais pilotes doivent porter un code TEST_ et un libellé TEST ' using errcode='22023';end if;
 elsif p_items is not null then raise exception 'Les versions publiées ne sont pas modifiables' using errcode='22023';end if;
 select * into t from schoolnet_private.s7a_tariffs where id=p_id for update;
 if found and (t.school_id,t.school_year_id,t.level_id) is distinct from (p_school,p_year,p_level) then raise exception 'Accès refusé' using errcode='42501';end if;
 req:=jsonb_build_object('action',p_action,'expected_revision',p_expected_revision,'items',canon,'reason',reason);
 select * into ev from schoolnet_private.s7a_tariff_events where tariff_id=p_id and operation_id=p_operation;
 if found then
  if ev.actor_id<>auth.uid() or ev.request is distinct from req then raise exception 'Opération déjà utilisée' using errcode='PT409';end if;
  return ev.snapshot;
 end if;
 if p_action='create' then
  if t.id is not null or p_expected_revision<>0 or exists(select 1 from schoolnet_private.s7a_tariffs where (school_id,school_year_id,level_id)=(p_school,p_year,p_level) and state='draft') then raise exception 'Un brouillon existe déjà ou identifiant non disponible' using errcode='PT409';end if;
  select coalesce(max(version_number),0)+1 into next_version from schoolnet_private.s7a_tariffs where (school_id,school_year_id,level_id)=(p_school,p_year,p_level);
  insert into schoolnet_private.s7a_tariffs(id,school_id,school_year_id,level_id,version_number,revision,state,items,created_by,updated_by)
  values(p_id,p_school,p_year,p_level,next_version,1,'draft',canon,auth.uid(),auth.uid());
 else
  if t.id is null then raise exception 'Accès refusé' using errcode='42501';end if;
  if t.state<>'draft' or t.revision<>p_expected_revision then raise exception 'Version figée ou modifiée, actualisez' using errcode='PT409';end if;
  if p_action='publish' then
   select * into prior from schoolnet_private.s7a_tariffs where (school_id,school_year_id,level_id)=(p_school,p_year,p_level) and state='active' for update;
   if found then
     update schoolnet_private.s7a_tariffs set state='superseded',closed_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid(),revision=revision+1 where id=prior.id;
     -- An internally generated event ID avoids collision with user operation IDs in the old version.
     perform schoolnet_private.s7a_record(prior.id,gen_random_uuid(),'supersede','Remplacé par la version '||t.version_number,jsonb_build_object('superseded_by',p_id,'publish_operation',p_operation));
   end if;
   update schoolnet_private.s7a_tariffs set state='active',published_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid(),revision=revision+1 where id=p_id;
  elsif p_action='discard' then
   update schoolnet_private.s7a_tariffs set state='discarded',closed_at=clock_timestamp(),updated_at=clock_timestamp(),updated_by=auth.uid(),revision=revision+1 where id=p_id;
  else
   update schoolnet_private.s7a_tariffs set items=canon,updated_at=clock_timestamp(),updated_by=auth.uid(),revision=revision+1 where id=p_id;
  end if;
 end if;
 return schoolnet_private.s7a_record(p_id,p_operation,p_action,reason,req);
end $$;
create or replace function public.schoolnet_s7b_issue(p_school uuid,p_year uuid,p_enrollment uuid,p_expected_tariff uuid,p_operation uuid,p_reason text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare o record; t schoolnet_private.s7a_tariffs%rowtype; existing schoolnet_private.s7b_claims%rowtype; c schoolnet_private.s7b_claims%rowtype; y public.school_years%rowtype; items jsonb; snap jsonb; item jsonb; inst jsonb; reason_text text:=btrim(p_reason);
begin
 perform schoolnet_private.s7i_lock(p_school,p_year);
 if not schoolnet_private.s7a_allowed(p_school) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_year is null or p_enrollment is null or p_expected_tariff is null or p_operation is null or reason_text is null or char_length(reason_text) not between 3 and 500 then raise exception 'Inscription, barème et motif requis' using errcode='22023';end if;
 -- Repeated operation returns only the exact previous result, never creates a second debt.
 select * into existing from schoolnet_private.s7b_claims where operation_id=p_operation and school_id=p_school;
 if found then
  if (existing.enrollment_id,existing.school_year_id,existing.tariff_id,existing.issued_by,existing.reason) is distinct from (p_enrollment,p_year,p_expected_tariff,auth.uid(),reason_text) then raise exception 'Opération déjà utilisée' using errcode='PT409';end if;
  return schoolnet_private.s7b_snapshot(existing.id)-'operation_id';
 end if;
 select * into o from schoolnet_private.s7b_official(p_school,p_year,p_enrollment,1,0,true);
 if not found then raise exception 'Inscription officielle non admissible' using errcode='42501';end if;
 y:=schoolnet_private.s7a_scope_lock(p_school,p_year,o.level_id);
 -- Recheck under the shared 7.A scope lock (including concurrent retries).
 select * into existing from schoolnet_private.s7b_claims where operation_id=p_operation and school_id=p_school;
 if found then
  if (existing.enrollment_id,existing.school_year_id,existing.tariff_id,existing.issued_by,existing.reason) is distinct from (p_enrollment,p_year,p_expected_tariff,auth.uid(),reason_text) then raise exception 'Opération déjà utilisée' using errcode='PT409';end if;
  return schoolnet_private.s7b_snapshot(existing.id)-'operation_id';
 end if;
 if exists(select 1 from schoolnet_private.s7b_claims where enrollment_id=o.enrollment_id or (student_id,school_year_id)=(o.student_id,p_year)) then raise exception 'Créance initiale déjà enregistrée' using errcode='PT409';end if;
 select * into t from schoolnet_private.s7a_tariffs where (school_id,school_year_id,level_id)=(p_school,p_year,o.level_id) and state='active' for share;
 if not found or t.id<>p_expected_tariff then raise exception 'Barème actif modifié ou absent : actualisez' using errcode='PT409';end if;
 items:=schoolnet_private.s7a_normalize(t.items,y.starts_on,y.ends_on);
 if items is distinct from t.items then raise exception 'Barème non canonique' using errcode='PT409';end if;
 snap:=schoolnet_private.s7a_snapshot(t.id);
 begin
  insert into schoolnet_private.s7b_claims(enrollment_id,enrollment_number,student_id,student_name,school_id,school_year_id,class_id,class_name,level_id,tariff_id,tariff_version,gross_total,discount_total,net_total,operation_id,issued_by,reason)
  values(o.enrollment_id,o.enrollment_number,o.student_id,o.student_name,p_school,p_year,o.class_id,o.class_name,o.level_id,t.id,t.version_number,(snap->>'gross_total')::bigint,(snap->>'discount_total')::bigint,(snap->>'net_total')::bigint,p_operation,auth.uid(),reason_text) returning * into c;
 exception when unique_violation then raise exception 'Créance initiale ou opération déjà enregistrée' using errcode='PT409';end;
 for item in select value from jsonb_array_elements(items) loop
  insert into schoolnet_private.s7b_claim_lines(claim_id,code,label,gross,discount,discount_reason,net) values(c.id,item->>'code',item->>'label',(item->>'gross')::bigint,(item->>'discount')::bigint,item->>'discount_reason',(item->>'gross')::bigint-(item->>'discount')::bigint);
  for inst in select value from jsonb_array_elements(item->'installments') loop
   insert into schoolnet_private.s7b_installments(claim_id,code,due_on,amount) values(c.id,item->>'code',(inst->>'due_on')::date,(inst->>'amount')::bigint);
  end loop;
 end loop;
 if (select coalesce(sum(net),0) from schoolnet_private.s7b_claim_lines where claim_id=c.id)<>c.net_total or (select coalesce(sum(amount),0) from schoolnet_private.s7b_installments where claim_id=c.id)<>c.net_total then raise exception 'Incohérence de créance';end if;
 return schoolnet_private.s7b_snapshot(c.id)-'operation_id';
end $$;
create or replace function public.schoolnet_s7c_record(p_school uuid,p_year uuid,p_claim uuid,p_amount bigint,p_method text,p_reference text,p_received_on date,p_expected_paid bigint,p_operation uuid,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare c schoolnet_private.s7b_claims%rowtype; p schoolnet_private.s7c_payments%rowtype; paid bigint; ref text:=nullif(upper(btrim(p_reference)),''); outstanding bigint; remaining bigint; applied bigint; inst record;
begin
 perform schoolnet_private.s7i_lock(p_school,p_year);
 if p_reference is not null and left(btrim(p_reference),5)<>'TEST-' then raise exception 'Référence de démonstration TEST- requise' using errcode='22023';end if;
 if not schoolnet_private.s7a_allowed(p_school) then raise exception 'Accès refusé' using errcode='42501';end if;
 -- Serialize revocation against a confirmed recording. Historical years remain payable.
 perform 1 from public.schoolnet_school_memberships m join public.schoolnet_schools s on s.id=m.school_id and s.status='active'
 where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null for share of m,s;
 if not found or not schoolnet_private.s7a_allowed(p_school) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_operation is null or p_confirmed is distinct from true or p_expected_paid is null or p_expected_paid<0 or p_amount is null or p_amount<=0 or p_method is null or p_method not in('cash','mobile_money','bank_transfer','cheque') or (ref is not null and (char_length(ref) not between 3 and 120 or ref ~ '[[:cntrl:]]')) or (p_method<>'cash' and ref is null) or p_received_on is null then raise exception 'Paiement, date, mode, référence et confirmation requis' using errcode='22023';end if;
 select * into c from schoolnet_private.s7b_claims where id=p_claim and school_id=p_school and school_year_id=p_year for update;
 if not found or not schoolnet_private.s7a_allowed(p_school) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into p from schoolnet_private.s7c_payments where operation_id=p_operation and school_id=p_school;
 if found then
  if p.replaces_payment_id is not null or exists(select 1 from schoolnet_private.s7f_reversals where payment_id=p.id) then raise exception 'Opération corrigée : actualisez' using errcode='PT409';end if;
  if (p.claim_id,p.amount,p.method,p.reference,p.received_on,p.expected_paid,p.recorded_by) is distinct from (p_claim,p_amount,p_method,ref,p_received_on,p_expected_paid,auth.uid()) then raise exception 'Opération déjà utilisée' using errcode='PT409';end if;
  return schoolnet_private.s7c_payment_snapshot(p.id);
 end if;
 if p_received_on<(c.issued_at at time zone 'Africa/Abidjan')::date or p_received_on>(current_timestamp at time zone 'Africa/Abidjan')::date then raise exception 'Date hors période autorisée' using errcode='22023';end if;
 if not schoolnet_private.s7f_account_ok(c.id) then raise exception 'Incohérence du compte' using errcode='PT409';end if;
 paid:=schoolnet_private.s7f_active_paid(c.id);
 if p_expected_paid<>paid then raise exception 'Solde modifié : actualisez' using errcode='PT409';end if;
 if p_amount>c.net_total-paid then raise exception 'Montant supérieur au reste dû' using errcode='PT409';end if;
 select coalesce(sum(balance),0)::bigint into outstanding from schoolnet_private.s7c_installments(c.id);
 if outstanding<>c.net_total-paid or exists(select 1 from schoolnet_private.s7c_installments(c.id) where balance<0) or exists(select 1 from schoolnet_private.s7c_payments pay where pay.claim_id=c.id and pay.amount<>(select coalesce(sum(a.amount),0) from schoolnet_private.s7c_allocations a where a.payment_id=pay.id)) then raise exception 'Incohérence du compte : opération bloquée' using errcode='PT409';end if;
 begin
  insert into schoolnet_private.s7c_payments(claim_id,school_id,operation_id,expected_paid,amount,method,reference,received_on,recorded_by)
  values(c.id,p_school,p_operation,p_expected_paid,p_amount,p_method,ref,p_received_on,auth.uid()) returning * into p;
 exception when unique_violation then raise exception 'Référence ou opération déjà enregistrée' using errcode='PT409';end;
 remaining:=p_amount;
 for inst in select * from schoolnet_private.s7c_installments(c.id) where balance>0 order by due_on,code collate "C" loop
  exit when remaining=0;
  applied:=least(remaining,inst.balance);
  insert into schoolnet_private.s7c_allocations(payment_id,claim_id,code,due_on,amount) values(p.id,c.id,inst.code,inst.due_on,applied);
  remaining:=remaining-applied;
 end loop;
 if remaining<>0 or not schoolnet_private.s7f_account_ok(c.id) or (select coalesce(sum(amount),0) from schoolnet_private.s7c_allocations where payment_id=p.id)<>p_amount then raise exception 'Affectation incomplète';end if;
 return schoolnet_private.s7c_payment_snapshot(p.id);
end $$;
create or replace function public.schoolnet_s7f_reverse(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid,p_expected_paid bigint,p_operation uuid,p_reason text,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare p schoolnet_private.s7c_payments%rowtype;r schoolnet_private.s7f_reversals%rowtype;reason_text text:=btrim(p_reason);paid bigint;
begin
 perform schoolnet_private.s7i_lock(p_school,p_year);
 p:=schoolnet_private.s7f_guard(p_school,p_year,p_claim,p_payment);
 if p_operation is null or p_confirmed is distinct from true or p_expected_paid is null or p_expected_paid<0 or reason_text is null or char_length(reason_text) not between 10 and 500 or reason_text ~ '[[:cntrl:]]' then raise exception 'Motif détaillé et confirmation requis' using errcode='22023';end if;
 select * into r from schoolnet_private.s7f_reversals where payment_id=p.id;
 if found then
  if (r.operation_id,r.reason,r.expected_paid,r.reversed_by) is distinct from (p_operation,reason_text,p_expected_paid,auth.uid()) then raise exception 'Encaissement déjà contre-passé' using errcode='PT409';end if;
  return schoolnet_private.s7c_payment_snapshot(p.id);
 end if;
 paid:=schoolnet_private.s7f_active_paid(p_claim);
 if paid<>p_expected_paid or paid<p.amount then raise exception 'Solde modifié : actualisez' using errcode='PT409';end if;
 begin
  insert into schoolnet_private.s7f_reversals(payment_id,claim_id,operation_id,amount,expected_paid,reason,reversed_by) values(p.id,p.claim_id,p_operation,p.amount,paid,reason_text,auth.uid());
 exception when unique_violation then raise exception 'Opération déjà utilisée' using errcode='PT409';end;
 if not schoolnet_private.s7f_account_ok(p_claim) or schoolnet_private.s7f_active_paid(p_claim)<>paid-p.amount then raise exception 'Contre-écriture incohérente' using errcode='PT409';end if;
 return schoolnet_private.s7c_payment_snapshot(p.id);
end $$;
create or replace function public.schoolnet_s7f_replace(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid,p_amount bigint,p_received_on date,p_expected_paid bigint,p_operation uuid,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare old schoolnet_private.s7c_payments%rowtype;p schoolnet_private.s7c_payments%rowtype;c schoolnet_private.s7b_claims%rowtype;paid bigint;remaining bigint;applied bigint;inst record;
begin
 perform schoolnet_private.s7i_lock(p_school,p_year);
 old:=schoolnet_private.s7f_guard(p_school,p_year,p_claim,p_payment);
 if p_operation is null or p_confirmed is distinct from true or p_amount is null or p_amount<=0 or p_received_on is null or p_expected_paid is null or p_expected_paid<0 then raise exception 'Montant, date et confirmation requis' using errcode='22023';end if;
 if not exists(select 1 from schoolnet_private.s7f_reversals where payment_id=old.id) then raise exception 'Encaissement non contre-passé' using errcode='PT409';end if;
 select * into p from schoolnet_private.s7c_payments where operation_id=p_operation and school_id=p_school;
 if found then
  if (p.replaces_payment_id,p.claim_id,p.amount,p.received_on,p.expected_paid,p.recorded_by) is distinct from (old.id,p_claim,p_amount,p_received_on,p_expected_paid,auth.uid()) or exists(select 1 from schoolnet_private.s7f_reversals where payment_id=p.id) then raise exception 'Opération déjà utilisée' using errcode='PT409';end if;
  return schoolnet_private.s7c_payment_snapshot(p.id);
 end if;
 if exists(select 1 from schoolnet_private.s7c_payments where replaces_payment_id=old.id) then raise exception 'Remplacement déjà enregistré' using errcode='PT409';end if;
 select * into strict c from schoolnet_private.s7b_claims where id=p_claim;
 if p_received_on<(c.issued_at at time zone 'Africa/Abidjan')::date or p_received_on>(current_timestamp at time zone 'Africa/Abidjan')::date then raise exception 'Date hors période autorisée' using errcode='22023';end if;
 paid:=schoolnet_private.s7f_active_paid(p_claim);
 if paid<>p_expected_paid or p_amount>c.net_total-paid then raise exception 'Solde modifié ou montant trop élevé' using errcode='PT409';end if;
 begin
  insert into schoolnet_private.s7c_payments(claim_id,school_id,operation_id,expected_paid,amount,method,reference,received_on,recorded_by,replaces_payment_id)
  values(c.id,p_school,p_operation,paid,p_amount,old.method,old.reference,p_received_on,auth.uid(),old.id) returning * into p;
 exception when unique_violation then raise exception 'Remplacement ou opération déjà enregistré' using errcode='PT409';end;
 remaining:=p_amount;
 for inst in select * from schoolnet_private.s7c_installments(c.id) where balance>0 order by due_on,code collate "C" loop
  exit when remaining=0;applied:=least(remaining,inst.balance);
  insert into schoolnet_private.s7c_allocations(payment_id,claim_id,code,due_on,amount) values(p.id,c.id,inst.code,inst.due_on,applied);
  remaining:=remaining-applied;
 end loop;
 if remaining<>0 or not schoolnet_private.s7f_account_ok(c.id) or schoolnet_private.s7f_active_paid(c.id)<>paid+p_amount then raise exception 'Imputation incohérente' using errcode='PT409';end if;
 return schoolnet_private.s7c_payment_snapshot(p.id);
end $$;
create function schoolnet_private.s7i_render(p_number text,p_snapshot jsonb)
returns bytea language plpgsql immutable set search_path=pg_catalog as $$
declare lines text[]:='{}'; fee jsonb; ops text; objects text[]; kids text:='';doc text:=E'%PDF-1.4\n%SCHOOLNET\n';offsets int[]:='{}';xref int;pages int;pg int;i int;j int;idx int;amount bigint;navy text:='0.08 0.15 0.28';blue text:='0.14 0.33 0.65';white text:='1 1 1';amber text:='0.45 0.25 0.06';
begin
 amount:=(p_snapshot->>'amount')::bigint;
 if p_number !~ '^REC-TEST-[0-9]{10}$' or p_snapshot->>'document_mode' is distinct from 'pilot_test' or amount<=0 or p_snapshot->>'currency'<>'XOF' or jsonb_typeof(p_snapshot->'fees')<>'array' or jsonb_array_length(p_snapshot->'fees') not between 1 and 20 then raise exception 'Source PDF invalide' using errcode='22023';end if;
 lines:=lines||schoolnet_private.s7d_wrap('Établissement : '||(p_snapshot->>'school_name')||' ('||(p_snapshot->>'school_code')||')');
 lines:=lines||schoolnet_private.s7d_wrap('Année scolaire : '||(p_snapshot->>'school_year'));
 lines:=lines||schoolnet_private.s7d_wrap('Élève : '||(p_snapshot->>'student_name'));
 lines:=lines||schoolnet_private.s7d_wrap('Inscription : '||(p_snapshot->>'enrollment_number'));
 lines:=lines||schoolnet_private.s7d_wrap('Classe : '||(p_snapshot->>'class_name'));
 lines:=lines||ARRAY['','DÉTAIL DE L''ENCAISSEMENT'];
 lines:=lines||schoolnet_private.s7d_wrap('Mode : '||(p_snapshot->>'method_label'));
 lines:=lines||schoolnet_private.s7d_wrap('Date de réception : '||(p_snapshot->>'received_on'));
 lines:=lines||schoolnet_private.s7d_wrap('Référence : '||coalesce(p_snapshot->>'reference','Non renseignée'));
 lines:=lines||schoolnet_private.s7d_wrap('Transaction interne : '||(p_snapshot->>'payment_id'));
 lines:=lines||schoolnet_private.s7d_wrap('Émis le : '||(p_snapshot->>'issued_on')||' (UTC)');
 lines:=lines||schoolnet_private.s7d_wrap('Émis par : '||(p_snapshot->>'issuer_name'));
 lines:=lines||ARRAY['','IMPUTATION DU VERSEMENT PAR FRAIS'];
 for fee in select value from jsonb_array_elements(p_snapshot->'fees') loop
  lines:=lines||schoolnet_private.s7d_wrap((fee->>'code')||' - '||(fee->>'label')||' : '||schoolnet_private.s7d_money((fee->>'amount')::bigint));
 end loop;
 lines:=lines||ARRAY['','Signature manuscrite du responsable :','','____________________________________________','', 'SIMULATION - Aucun encaissement réel.', 'Document interne TEST sans valeur fiscale.'];
 pages:=ceil(cardinality(lines)::numeric/35)::int;
 if pages<1 or pages>8 then raise exception 'Document trop long' using errcode='22023';end if;
 for pg in 1..pages loop kids:=kids||' '||(5+(pg-1)*2)||' 0 R';end loop;
 objects:=ARRAY['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Count '||pages||' /Kids ['||kids||' ] >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>'];
 for pg in 1..pages loop
  ops:=E'0.08 0.15 0.28 rg 0 750 595 92 re f\n';
  ops:=ops||schoolnet_private.s7d_pdf_text(42,810,13,true,white,'SCHOOLNET');
  ops:=ops||schoolnet_private.s7d_pdf_text(42,779,20,true,white,'Reçu interne SCHOOLNET');
  ops:=ops||schoolnet_private.s7d_pdf_text(42,757,11,true,white,p_number);
  ops:=ops||E'0.96 0.93 0.86 rg 42 711 511 25 re f\n';
  ops:=ops||schoolnet_private.s7d_pdf_text(53,720,10,true,amber,'DÉMONSTRATION TEST - AUCUN PAIEMENT RÉEL');
  ops:=ops||E'0.91 0.95 0.99 rg 42 668 511 35 re f\n';
  ops:=ops||schoolnet_private.s7d_pdf_text(53,679,16,true,blue,'Montant simulé : '||schoolnet_private.s7d_money(amount));
  for j in 1..35 loop
   idx:=(pg-1)*35+j;exit when idx>cardinality(lines);
   if lines[idx]<>'' then ops:=ops||schoolnet_private.s7d_pdf_text(51,647-(j-1)*16,10,lines[idx] in('DÉTAIL DE L''ENCAISSEMENT','IMPUTATION DU VERSEMENT PAR FRAIS'),navy,lines[idx]);end if;
  end loop;
  ops:=ops||E'0.82 0.87 0.93 RG 0.7 w 42 68 m 553 68 l S\n';
  ops:=ops||schoolnet_private.s7d_pdf_text(42,48,9,false,navy,p_number||'  |  Page '||pg||' / '||pages);
  ops:=ops||schoolnet_private.s7d_pdf_text(42,32,8,false,navy,'Modèle de démonstration - document interne sans valeur fiscale.');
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
revoke all on function schoolnet_private.s7i_render(text,jsonb) from public,anon,authenticated,service_role;
alter table schoolnet_private.s7d_receipts drop constraint s7d_receipts_receipt_number_check;
alter table schoolnet_private.s7d_receipts drop constraint s7d_receipts_renderer_version_check;
alter table schoolnet_private.s7d_receipts add constraint s7i_receipt_number_version_check check(
 (renderer_version='S7D_PDF_V1' and receipt_number ~ '^REC-SBX-[0-9]{10}$') or
 (renderer_version='S7I_PDF_TEST_V1' and receipt_number ~ '^REC-TEST-[0-9]{10}$' and snapshot->>'document_mode' is not distinct from 'pilot_test'));
create or replace function public.schoolnet_s7d_issue(p_school uuid,p_year uuid,p_claim uuid,p_payment uuid,p_confirmed boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare pay schoolnet_private.s7c_payments%rowtype; c schoolnet_private.s7b_claims%rowtype;r schoolnet_private.s7d_receipts%rowtype; snap jsonb; fees jsonb; seq_no bigint; number text; pdf bytea; issued timestamptz:=clock_timestamp(); school_name text;school_code text;year_name text;issuer text;
begin
 perform schoolnet_private.s7i_lock(p_school,p_year);
 pay:=schoolnet_private.s7d_source(p_school,p_year,p_claim,p_payment,true);
 if p_confirmed is distinct from true then raise exception 'Confirmation requise' using errcode='22023';end if;
 select * into r from schoolnet_private.s7d_receipts where payment_id=pay.id;
 if found then return schoolnet_private.s7d_meta(r.id);end if;
 select * into strict c from schoolnet_private.s7b_claims where id=pay.claim_id;
 select name,code into strict school_name,school_code from public.schoolnet_schools where id=p_school;
 select name into strict year_name from public.school_years where id=p_year;
 select coalesce(nullif(btrim(full_name),''),'Responsable habilité') into strict issuer from public.profiles where id=auth.uid();
 select coalesce(jsonb_agg(to_jsonb(x) order by x.code collate "C"),'[]') into fees from (
 select a.code,l.label,sum(a.amount)::bigint amount from schoolnet_private.s7c_allocations a join schoolnet_private.s7b_claim_lines l on (l.claim_id,l.code)=(a.claim_id,a.code)
 where a.payment_id=pay.id and a.claim_id=c.id group by a.code,l.label)x;
 if (select coalesce(sum((v->>'amount')::bigint),0) from jsonb_array_elements(fees) a(v))<>pay.amount or jsonb_array_length(fees) not between 1 and 20 then raise exception 'Imputation incohérente : reçu bloqué' using errcode='PT409';end if;
 snap:=jsonb_build_object('school_id',p_school,'school_name',school_name,'school_code',school_code,'school_year_id',p_year,'school_year',year_name,'claim_id',c.id,'student_name',c.student_name,'enrollment_number',c.enrollment_number,'class_name',c.class_name,'payment_id',pay.id,'amount',pay.amount,'currency',pay.currency,'method_label',case pay.method when 'cash' then 'Espèces' when 'mobile_money' then 'Mobile Money' when 'bank_transfer' then 'Virement' when 'cheque' then 'Chèque encaissé' end,'reference',pay.reference,'received_on',to_char(pay.received_on,'DD/MM/YYYY'),'issued_on',to_char(issued at time zone 'UTC','DD/MM/YYYY HH24:MI:SS'),'issuer_name',issuer,'fees',fees);
 snap:=snap||jsonb_build_object('document_mode','pilot_test');
 seq_no:=nextval('schoolnet_private.s7i_receipt_seq');number:='REC-TEST-'||lpad(seq_no::text,10,'0');
 pdf:=schoolnet_private.s7i_render(number,snap);
 insert into schoolnet_private.s7d_receipts(payment_id,receipt_number,snapshot,issued_by,issued_at,renderer_version,pdf_bytes,sha256)
 values(pay.id,number,snap,auth.uid(),issued,'S7I_PDF_TEST_V1',pdf,encode(extensions.digest(pdf,'sha256'),'hex')) returning * into r;
 return schoolnet_private.s7d_meta(r.id);
end $$;
-- All public RPCs still require real authenticated role, exact enabled school and original checks.
-- Empty pilot table => zero usable API even if UI flags are enabled.
do $grants$
declare r record; n int;
begin
 select count(*) into n from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace where ns.nspname='public' and p.proname~'^schoolnet_s7[a-f]_';
 if n<>16 then raise exception 'Expected exactly sixteen financial RPCs';end if;
 for r in select format('%I.%I(%s)',ns.nspname,p.proname,oidvectortypes(p.proargtypes)) signature from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace where ns.nspname='public' and p.proname~'^schoolnet_s7[a-f]_'
 loop
 execute format('revoke all on function %s from public,anon,authenticated,service_role',r.signature);
 execute format('grant execute on function %s to authenticated',r.signature);
 end loop;
end $grants$;
-- No pilot scope or money data created by this candidate.

commit;