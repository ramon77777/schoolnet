-- Run after the exact real-ledger and tariff-preparation migrations in one
-- transaction on the sandbox. No real Auth, membership, school or enrollment
-- writes. The caller MUST roll back the transaction.
do $sandbox_only$ begin
 if to_regclass('public.student_enrollments') is not null then raise exception 'Sandbox only: official registry exists';end if;
 if exists(select 1 from schoolnet_finance_real.scopes) then raise exception 'Sandbox only: pre-existing scope';end if;
end $sandbox_only$;
create temp table qa_preparation_result(label text primary key);
do $acl$
declare f record; args text; q text; dummy uuid:='00000000-0000-4000-8000-000000000001';
begin
 for f in select p.oid,p.proname,p.prosecdef,p.proconfig,p.proargtypes from pg_proc p join pg_namespace x on x.oid=p.pronamespace where x.nspname='public' and p.proname like 'schoolnet_real_s7%' loop
  if f.prosecdef or not 'search_path=pg_catalog'=any(f.proconfig) or not has_function_privilege('authenticated',f.oid,'EXECUTE') or has_function_privilege('anon',f.oid,'EXECUTE') or has_function_privilege('service_role',f.oid,'EXECUTE') then raise exception 'Public RPC ACL %',f.proname;end if;
  select string_agg(case when x::regtype::text='uuid' then quote_literal(dummy::text)||'::uuid' when x::regtype::text='text' then quote_literal('x')||'::text' when x::regtype::text='jsonb' then quote_literal('[]')||'::jsonb' when x::regtype::text='boolean' then 'true' when x::regtype::text='date' then quote_literal('2026-12-30')||'::date' else '0::'||x::regtype::text end,',' order by ord) into args from unnest(f.proargtypes::oid[]) with ordinality a(x,ord);
  q:=format('select public.%I(%s)',f.proname,coalesce(args,''));
  begin execute q;raise exception 'Unauthenticated access %',f.proname;exception when insufficient_privilege then insert into qa_preparation_result values('Anonymous denied '||f.proname);end;
 end loop;
 if (select count(*) from qa_preparation_result)<>17 then raise exception 'Unexpected public RPC count';end if;
 if exists(select 1 from pg_proc p join pg_namespace x on x.oid=p.pronamespace cross join (values('anon'),('authenticated'),('service_role')) roles(role) where x.nspname='schoolnet_finance_real' and has_function_privilege(roles.role,p.oid,'EXECUTE')) then raise exception 'Private function grants';end if;
 if (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='schoolnet_finance_real' and c.relkind='r' and c.relrowsecurity)<>10 then raise exception 'Real RLS';end if;
 if exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace cross join (values('anon'),('authenticated'),('service_role')) roles(role) where n.nspname='schoolnet_finance_real' and c.relkind='r' and has_table_privilege(roles.role,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')) then raise exception 'Real table grants';end if;
 insert into qa_preparation_result values('Private functions and tables remain private');
end $acl$;
-- Simulate role/session/membership only in isolated definitions and temp rows.
create temp table qa_actor(actor uuid,actor_role text,session_id uuid);
create temp table qa_memberships(school_id uuid,user_id uuid,member_role text,status text,revoked_at timestamptz);
create temp table qa_sessions(id uuid,user_id uuid,not_after timestamptz);
do $sim$
declare p record; definition text;
begin
 for p in select proc.oid from pg_proc proc join pg_namespace n on n.oid=proc.pronamespace where n.nspname in ('schoolnet_finance_real','schoolnet_finance_real_rpc') loop
  definition:=pg_get_functiondef(p.oid);
  definition:=replace(definition,'schoolnet_private.s6a_actor_role()','(select a.actor_role from pg_temp.qa_actor a where exists(select 1 from pg_temp.qa_sessions ss where ss.id=a.session_id and ss.user_id=a.actor and (ss.not_after is null or ss.not_after>now())))');
  definition:=replace(definition,'auth.uid()','(select actor from pg_temp.qa_actor)');
  definition:=replace(definition,'auth.jwt()->>''session_id''','(select session_id::text from pg_temp.qa_actor)');
  definition:=replace(definition,'auth.sessions','pg_temp.qa_sessions');
  definition:=replace(definition,'public.schoolnet_school_memberships','pg_temp.qa_memberships');
  if definition<>pg_get_functiondef(p.oid) then execute definition;end if;
 end loop;
end $sim$;

do $qa$
declare a uuid; s uuid; y public.school_years%rowtype; c public.classes%rowtype; sid uuid:=gen_random_uuid();
 d uuid:=gen_random_uuid(); d2 uuid:=gen_random_uuid(); op uuid:=gen_random_uuid(); foreign_id uuid:=gen_random_uuid(); items jsonb; x jsonb; ctx jsonb;
begin
 select id into strict a from public.profiles where role::text='admin' limit 1;
 select c0.* into strict c from public.classes c0 join public.school_years y0 on y0.id=c0.school_year_id and y0.is_current join public.schoolnet_schools s0 on s0.id=c0.school_id and s0.status='active' where c0.learning_context='school' limit 1;
 s:=c.school_id; select * into strict y from public.school_years where id=c.school_year_id;
 insert into qa_actor values(a,'school_admin',sid);
 insert into qa_memberships values(s,a,'school_admin','active',null);
 insert into qa_sessions values(sid,a,now()+interval '1 hour');
 ctx:=public.schoolnet_real_s7a_tariff_context();
 if jsonb_array_length(ctx->'schools')<>1 or not exists(select 1 from jsonb_array_elements(ctx->'scopes') r where r->>'school'=s::text and r->>'year'=y.id::text and (r->>'level')::bigint=c.level_id and r->>'open'='false') then raise exception 'Draft context incorrect %',ctx;end if;
 if jsonb_array_length(public.schoolnet_real_s7a_context()->'schools')<>0 then raise exception 'Accounting context leaked';end if;
 insert into qa_preparation_result values('Tariff context available, original accounting context still empty');
 if public.schoolnet_real_s7a_list(s,y.id,c.level_id)->>'total'<>'0' then raise exception 'Initial draft list';end if;
 insert into qa_preparation_result values('Closed school can read empty draft list');
 items:=jsonb_build_array(jsonb_build_object('code','SCOLARITE','label','Scolarité','gross',100000,'discount',0,'discount_reason',null,'installments',jsonb_build_array(jsonb_build_object('due_on',y.starts_on,'amount',100000))));
 x:=public.schoolnet_real_s7a_command(s,y.id,c.level_id,d,op,'create',0,items,'Préparation isolée');
 if x->>'state'<>'draft' or x->>'revision'<>'1' or x->>'net_total'<>'100000' then raise exception 'Draft create';end if;
 if public.schoolnet_real_s7a_command(s,y.id,c.level_id,d,op,'create',0,items,'Préparation isolée') is distinct from x then raise exception 'Idempotency';end if;
 if public.schoolnet_real_s7a_get(d)->'tariff'->>'id'<>d::text or public.schoolnet_real_s7a_list(s,y.id,c.level_id)->>'total'<>'1' then raise exception 'Draft reads';end if;
 insert into qa_preparation_result values('Create, read and idempotent draft prior to approval');
 begin perform public.schoolnet_real_s7a_command(s,y.id,c.level_id,d2,gen_random_uuid(),'create',0,items,'Autre brouillon');raise exception 'Duplicate draft accepted';exception when sqlstate 'PT409' then null;end;
 begin perform public.schoolnet_real_s7a_command(s,y.id,c.level_id,d,gen_random_uuid(),'edit',0,items,'Version périmée');raise exception 'Stale revision accepted';exception when sqlstate 'PT409' then null;end;
 insert into qa_preparation_result values('One draft and optimistic revision enforced');
 begin perform public.schoolnet_real_s7a_command(s,y.id,c.level_id,d,gen_random_uuid(),'edit',1,jsonb_set(items,'{0,code}','"TEST_SCOLARITE"'),'Frais interdits');raise exception 'TEST accepted';exception when invalid_parameter_value then null;end;
 x:=public.schoolnet_real_s7a_command(s,y.id,c.level_id,d,gen_random_uuid(),'edit',1,items,'Correction isolée');
 if x->>'revision'<>'2' then raise exception 'Edit revision';end if;
 insert into qa_preparation_result values('Edit allowed, TEST fees rejected');
 begin perform public.schoolnet_real_s7a_command(s,y.id,c.level_id,d,gen_random_uuid(),'publish',2,null,'Validation non autorisée');raise exception 'Publish allowed';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_real_s7b_issue(s,y.id,d,d,gen_random_uuid(),'Créance interdite');raise exception 'Claim allowed';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_real_s7c_record(s,y.id,d,1,'cash',null,y.starts_on,0,gen_random_uuid(),true);raise exception 'Payment allowed';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_real_s7d_issue(s,y.id,d,d,true);raise exception 'Receipt allowed';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_real_s7e_dashboard(s,y.id);raise exception 'Accounting read allowed';exception when insufficient_privilege then null;end;
 insert into qa_preparation_result values('Publish, claim, payment, receipt and dashboard denied without business approval');
 begin perform public.schoolnet_real_s7a_list(foreign_id,y.id,c.level_id);raise exception 'Foreign school read';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_real_s7a_command(foreign_id,y.id,c.level_id,gen_random_uuid(),gen_random_uuid(),'create',0,items,'Autre école');raise exception 'Foreign school write';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_real_s7a_command(s,foreign_id,c.level_id,gen_random_uuid(),gen_random_uuid(),'create',0,items,'Autre année');raise exception 'Foreign year write';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_real_s7a_command(s,y.id,-1,gen_random_uuid(),gen_random_uuid(),'create',0,items,'Autre niveau');raise exception 'Foreign level write';exception when insufficient_privilege then null;end;
 insert into qa_preparation_result values('Cross-school, year and level denied');
 update qa_actor set actor_role='teacher';
 begin perform public.schoolnet_real_s7a_tariff_context();raise exception 'Teacher context';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_real_s7a_get(d);raise exception 'Teacher read';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_real_s7a_command(s,y.id,c.level_id,d,gen_random_uuid(),'edit',2,items,'Enseignant');raise exception 'Teacher write';exception when insufficient_privilege then null;end;
 update qa_actor set actor_role='school_admin';
 update qa_sessions set not_after=now()-interval '1 day';
 begin perform public.schoolnet_real_s7a_command(s,y.id,c.level_id,d,gen_random_uuid(),'edit',2,items,'Session expirée');raise exception 'Expired session';exception when insufficient_privilege then null;end;
 update qa_sessions set not_after=now()+interval '1 hour';
 update qa_memberships set status='revoked',revoked_at=now();
 begin perform public.schoolnet_real_s7a_get(d);raise exception 'Revoked read';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_real_s7a_command(s,y.id,c.level_id,d,gen_random_uuid(),'edit',2,items,'Accès révoqué');raise exception 'Revoked write';exception when insufficient_privilege then null;end;
 update qa_memberships set status='active',revoked_at=null;
 insert into qa_preparation_result values('Teacher, expired session and revoked membership denied');
 x:=public.schoolnet_real_s7a_command(s,y.id,c.level_id,d,gen_random_uuid(),'discard',2,null,'Abandon isolé');
 if x->>'state'<>'discarded' or x->>'revision'<>'3' or jsonb_array_length(public.schoolnet_real_s7a_get(d)->'events')<>3 then raise exception 'Discard and immutable audit';end if;
 perform public.schoolnet_real_s7a_command(s,y.id,c.level_id,d2,gen_random_uuid(),'create',0,items,'Nouveau brouillon');
 if exists(select 1 from schoolnet_finance_real.scopes) or exists(select 1 from schoolnet_finance_real.s7b_claims) or exists(select 1 from schoolnet_finance_real.s7c_payments) or exists(select 1 from schoolnet_finance_real.s7d_receipts) or exists(select 1 from schoolnet_finance_real.s7a_tariffs where state='active') then raise exception 'Draft effects';end if;
 insert into qa_preparation_result values('Discard, recreate, audited and no accounting writes');
 -- Test only the existing approval route under rollback. The new draft route never inserts a scope.
 insert into schoolnet_finance_real.scopes(school_id,school_year_id,enabled,approval_reference,signer_title,approved_by,approved_at) values(s,y.id,true,'Approbation isolée','Responsable établissement',a,now());
 if not exists(select 1 from jsonb_array_elements(public.schoolnet_real_s7a_tariff_context()->'scopes') r where r->>'school'=s::text and r->>'year'=y.id::text and r->>'open'='true') then raise exception 'Approved context';end if;
 x:=public.schoolnet_real_s7a_command(s,y.id,c.level_id,d2,gen_random_uuid(),'publish',1,null,'Approbation isolée');
 if x->>'state'<>'active' then raise exception 'Approved publish regression';end if;
 update schoolnet_finance_real.scopes set enabled=false;
 begin perform public.schoolnet_real_s7a_get(d2);raise exception 'Published read after closure';exception when insufficient_privilege then null;end;
 if public.schoolnet_real_s7a_list(s,y.id,c.level_id)->>'total'<>'1' then raise exception 'Published history leaked';end if;
 insert into qa_preparation_result values('Approved publish preserved; closing scope hides published tariff');
end $qa$;
select count(*) as passed,array_agg(label order by label) as checks from qa_preparation_result;
