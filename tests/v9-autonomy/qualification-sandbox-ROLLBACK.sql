-- Exact migrations loaded in one sandbox transaction, then this proof. Roll back.
do $sandbox_only$ begin
 if to_regclass('public.student_enrollments') is not null or exists(select 1 from schoolnet_finance_real.scopes) or exists(select 1 from schoolnet_private.s6c_policy_versions) then raise exception 'Isolated sandbox required';end if;
end $sandbox_only$;
create temp table qa_autonomy(label text primary key);
do $acl$
declare f record;
begin
 for f in select p.oid,p.proname,p.prosecdef,p.proconfig from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname in ('schoolnet_real_s7a_local_publish','schoolnet_s6c_policy_context','schoolnet_s6c_policy_command') loop
  if f.prosecdef or not 'search_path=pg_catalog'=any(f.proconfig) or not has_function_privilege('authenticated',f.oid,'execute') or has_function_privilege('anon',f.oid,'execute') or has_function_privilege('service_role',f.oid,'execute') then raise exception 'RPC ACL %',f.proname;end if;
 end loop;
 if has_schema_privilege('authenticated','schoolnet_private','USAGE') or has_table_privilege('authenticated','schoolnet_private.s6c_local_policy_events','SELECT,INSERT,UPDATE,DELETE') or not (select relrowsecurity from pg_class where oid='schoolnet_private.s6c_local_policy_events'::regclass) then raise exception 'Policy journal exposure';end if;
 begin perform public.schoolnet_s6c_policy_context();raise exception 'Anonymous catalogue';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_s6c_policy_command(null,null,null,null,'create','x',true);raise exception 'Anonymous discipline command';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_real_s7a_local_publish(null,null,null,null,null,null,'x','x',true);raise exception 'Anonymous finance command';exception when insufficient_privilege then null;end;
 insert into qa_autonomy values('Authenticated invoker wrappers, no anonymous or direct private-table access');
end $acl$;
create temp table qa_actor(actor uuid,actor_role text,session_id uuid);
create temp table qa_memberships(school_id uuid,user_id uuid,member_role text,status text,revoked_at timestamptz);
create temp table qa_sessions(id uuid,user_id uuid,not_after timestamptz);
create temp table qa_profiles(id uuid,role text,full_name text);
create temp table qa_users(id uuid,deleted_at timestamptz,banned_until timestamptz,email_confirmed_at timestamptz,is_anonymous boolean);
-- Substitute only identity sources in the isolated transaction; the original SQL
-- functions and actual catalogue/accounting tables are used for all transitions.
do $sim$
declare p record; definition text;
begin
 for p in select proc.oid from pg_proc proc join pg_namespace n on n.oid=proc.pronamespace where n.nspname in ('schoolnet_finance_real','schoolnet_finance_real_rpc','schoolnet_local_management_rpc') or (n.nspname='schoolnet_private' and proc.proname in ('s6c_local_school_allowed','s6c_local_school_lock','s6c_catalog_draft','s6c_catalog_control','s6c_delegation_current','s6c_delegation_lock','s6c_review_control','s6c_review_current','s6c_review_lock')) loop
  definition:=pg_get_functiondef(p.oid);
  definition:=replace(definition,'schoolnet_private.s6a_actor_role()','(select a.actor_role from pg_temp.qa_actor a where exists(select 1 from pg_temp.qa_sessions ss where ss.id=a.session_id and ss.user_id=a.actor and (ss.not_after is null or ss.not_after>now())))');
  definition:=replace(definition,'auth.uid()','(select actor from pg_temp.qa_actor)');
  definition:=replace(definition,'auth.jwt()->>''session_id''','(select session_id::text from pg_temp.qa_actor)');
  definition:=replace(definition,'auth.sessions','pg_temp.qa_sessions');
  definition:=replace(definition,'public.schoolnet_school_memberships','pg_temp.qa_memberships');
  definition:=replace(definition,'public.profiles','pg_temp.qa_profiles');
  definition:=replace(definition,'auth.users','pg_temp.qa_users');
  if definition<>pg_get_functiondef(p.oid) then execute definition;end if;
 end loop;
end $sim$;
do $qa$
declare a uuid; b uuid; s uuid; y public.school_years%rowtype; c public.classes%rowtype; sid uuid:=gen_random_uuid(); other uuid:=gen_random_uuid();
 d uuid:=gen_random_uuid(); d2 uuid:=gen_random_uuid(); op uuid:=gen_random_uuid(); pol uuid:=gen_random_uuid(); pol2 uuid:=gen_random_uuid(); cop uuid:=gen_random_uuid(); fee jsonb; measures jsonb; delegates jsonb; x jsonb;
begin
 select id into strict a from public.profiles where role::text='admin' limit 1;
 select id into strict b from public.profiles where role::text='student' limit 1;
 select c0.* into strict c from public.classes c0 join public.school_years y0 on y0.id=c0.school_year_id and y0.is_current join public.schoolnet_schools s0 on s0.id=c0.school_id and s0.status='active' where c0.learning_context='school' limit 1;
 s:=c.school_id; select * into strict y from public.school_years where id=c.school_year_id;
 insert into qa_actor values(a,'school_admin',sid);
 insert into qa_memberships values(s,a,'school_admin','active',null),(s,b,'school_admin','active',null);
 insert into qa_sessions values(sid,a,now()+interval '1 hour');
 insert into qa_profiles values(a,'school_admin','Autorité isolée A'),(b,'school_admin','Autorité isolée B');
 insert into qa_users values(a,null,null,now(),false),(b,null,null,now(),false);
 fee:=jsonb_build_array(jsonb_build_object('code','SCOLARITE','label','Scolarité','gross',100000,'discount',0,'discount_reason',null,'installments',jsonb_build_array(jsonb_build_object('due_on',y.starts_on,'amount',100000))));
 perform public.schoolnet_real_s7a_command(s,y.id,c.level_id,d,gen_random_uuid(),'create',0,fee,'Brouillon isolé');
 begin perform public.schoolnet_real_s7a_local_publish(s,y.id,c.level_id,d,op,1,'Approbation documentée','Responsable',false);raise exception 'No confirmation accepted';exception when invalid_parameter_value then null;end;
 begin perform public.schoolnet_real_s7a_local_publish(s,y.id,c.level_id,d,op,99,'Approbation documentée','Responsable',true);raise exception 'Wrong revision accepted';exception when sqlstate 'PT409' then null;end;
 begin perform public.schoolnet_real_s7a_local_publish(other,y.id,c.level_id,d,op,1,'Approbation documentée','Responsable',true);raise exception 'Other school accepted';exception when insufficient_privilege then null;end;
 if exists(select 1 from schoolnet_finance_real.scopes) then raise exception 'Partial scope opening';end if;
 insert into qa_autonomy values('Finance: missing confirmation, wrong revision and foreign school denied; atomic rollback');
 begin perform public.schoolnet_real_s7a_command(s,y.id,c.level_id,d,op,'publish',1,null,'Contournement');raise exception 'Direct publish accepted';exception when insufficient_privilege then null;end;
 x:=public.schoolnet_real_s7a_local_publish(s,y.id,c.level_id,d,op,1,'Approbation documentée','Responsable',true);
 if x->>'state'<>'active' or not exists(select 1 from schoolnet_finance_real.scopes where school_id=s and school_year_id=y.id and enabled and approved_by=a and approval_reference='Approbation documentée') then raise exception 'Local approval not recorded';end if;
 if public.schoolnet_real_s7a_local_publish(s,y.id,c.level_id,d,op,1,'Approbation documentée','Responsable',true) is distinct from x then raise exception 'Replay changed';end if;
 if jsonb_array_length(public.schoolnet_real_s7a_context()->'schools')<>1 or exists(select 1 from schoolnet_finance_real.s7b_claims) or exists(select 1 from schoolnet_finance_real.s7c_payments) or exists(select 1 from schoolnet_finance_real.s7d_receipts) then raise exception 'Unintended accounting movement';end if;
 insert into qa_autonomy values('Finance: local validation opens exact scope, publishes one tariff, no financial movement');
 perform public.schoolnet_real_s7a_command(s,y.id,c.level_id,d2,gen_random_uuid(),'create',0,fee,'Autre version');
 update schoolnet_finance_real.scopes set enabled=false;
 begin perform public.schoolnet_real_s7a_local_publish(s,y.id,c.level_id,d2,gen_random_uuid(),1,'Tentative de reprise','Responsable',true);raise exception 'Suspension bypass';exception when insufficient_privilege then null;end;
 if exists(select 1 from schoolnet_finance_real.scopes where enabled) then raise exception 'Suspension changed';end if;
 if not exists(select 1 from jsonb_array_elements(public.schoolnet_real_s7a_tariff_context()->'scopes') z where z->>'school'=s::text and z->>'year'=y.id::text and z->>'suspended'='true' and z->>'open'='false') then raise exception 'Suspension not exposed';end if;
 insert into qa_autonomy values('Finance: an existing technical suspension cannot be bypassed');

 x:=public.schoolnet_s6c_policy_context();
 if jsonb_array_length(x->'schools')<>1 or jsonb_array_length(x->'policies')<>0 then raise exception 'Initial catalog';end if;
 x:=public.schoolnet_s6c_policy_context(s,y.id);
 if jsonb_array_length(x->'authorities')<>2 or jsonb_array_length(x->'policies')<>0 then raise exception 'Scoped authorities %',x;end if;
 begin perform public.schoolnet_s6c_policy_context(other,y.id);raise exception 'Foreign context';exception when insufficient_privilege then null;end;
 insert into qa_autonomy values('Discipline: authorized school and nominative authorities only');
 measures:=jsonb_build_array(jsonb_build_object('code','MESURE_QA','label','Mesure de recette isolée','authority_label','Responsable habilité','allow_self_decision',false));
 delegates:=jsonb_build_array(jsonb_build_object('measure_code','MESURE_QA','authority_id',a,'delegation_ref','Mandat isolé A','valid_from',y.starts_on,'valid_to',y.ends_on),jsonb_build_object('measure_code','MESURE_QA','authority_id',b,'delegation_ref','Mandat isolé B','valid_from',y.starts_on,'valid_to',y.ends_on));
 begin perform public.schoolnet_s6c_policy_command(s,y.id,pol,cop,'create','Règlement isolé',false,measures,delegates);raise exception 'No confirmation';exception when invalid_parameter_value then null;end;
 begin perform public.schoolnet_s6c_policy_command(s,y.id,pol,cop,'create','Règlement isolé',true,measures,'[]');raise exception 'No authorities accepted';exception when invalid_parameter_value then null;end;
 begin perform public.schoolnet_s6c_policy_command(s,y.id,pol,cop,'create','Règlement isolé',true,measures,jsonb_set(delegates,'{0,authority_id}',to_jsonb(other)));raise exception 'Foreign authority accepted';exception when invalid_parameter_value then null;end;
 if exists(select 1 from schoolnet_private.s6c_policy_versions) then raise exception 'Partial policy';end if;
 x:=public.schoolnet_s6c_policy_command(s,y.id,pol,cop,'create','Règlement isolé',true,measures,delegates);
 if x->>'state'<>'draft' or not exists(select 1 from schoolnet_private.s6c_policy_versions where id=pol and created_by=a::text and state='draft') then raise exception 'Draft audit';end if;
 if public.schoolnet_s6c_policy_command(s,y.id,pol,cop,'create','Règlement isolé',true,measures,delegates)->>'replayed'<>'true' then raise exception 'Draft replay';end if;
 insert into qa_autonomy values('Discipline: exact draft and authorities, validation inputs and idempotency');
 begin perform public.schoolnet_s6c_policy_command(s,y.id,pol,gen_random_uuid(),'allow_family','Permission isolée',true);raise exception 'Family permission without approved policy';exception when sqlstate 'PT409' then null;end;
 begin perform public.schoolnet_s6c_policy_command(s,y.id,pol,gen_random_uuid(),'approve','Validation isolée',false);raise exception 'No approval confirmation';exception when invalid_parameter_value then null;end;
 update qa_memberships set status='revoked',revoked_at=now() where user_id=b;
 begin perform public.schoolnet_s6c_policy_command(s,y.id,pol,gen_random_uuid(),'approve','Validation isolée',true);raise exception 'Stale delegate accepted';exception when sqlstate 'PT409' then null;end;
 update qa_memberships set status='active',revoked_at=null where user_id=b;
 x:=public.schoolnet_s6c_policy_command(s,y.id,pol,gen_random_uuid(),'approve','Validation isolée',true);
 if x->>'state'<>'active' or not exists(select 1 from schoolnet_private.s6c_policy_versions where id=pol and approved_by=a::text and approval_ref='Validation isolée') then raise exception 'Approval audit';end if;
 if exists(select 1 from schoolnet_private.s6d_policy_permissions) then raise exception 'Implicit permission';end if;
 insert into qa_autonomy values('Discipline: explicit documented approval, rechecks authorities, no implicit family access');
 perform public.schoolnet_s6c_policy_command(s,y.id,pol2,gen_random_uuid(),'create','Autre règlement',true,measures,delegates);
 begin perform public.schoolnet_s6c_policy_command(s,y.id,pol2,gen_random_uuid(),'approve','Nouvelle validation',true);raise exception 'Two active policies';exception when sqlstate 'PT409' then null;end;
 begin perform public.schoolnet_s6c_policy_command(other,y.id,pol,gen_random_uuid(),'revoke','Autre établissement',true);raise exception 'Foreign policy action';exception when insufficient_privilege then null;end;
 update qa_actor set actor_role='teacher';
 begin perform public.schoolnet_s6c_policy_context(s,y.id);raise exception 'Teacher context';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_s6c_policy_command(s,y.id,pol,gen_random_uuid(),'revoke','Enseignant',true);raise exception 'Teacher action';exception when insufficient_privilege then null;end;
 update qa_actor set actor_role='school_admin';
 update qa_sessions set not_after=now()-interval '1 day';
 begin perform public.schoolnet_s6c_policy_command(s,y.id,pol,gen_random_uuid(),'revoke','Session expirée',true);raise exception 'Expired session';exception when insufficient_privilege then null;end;
 update qa_sessions set not_after=now()+interval '1 hour';
 insert into qa_autonomy values('Discipline: one active policy and no cross-school, teacher or expired-session control');
 perform public.schoolnet_s6c_policy_command(s,y.id,pol,gen_random_uuid(),'grant_review','Mandat de réexamen',true,null,null,'MESURE_QA',b);
 if not schoolnet_private.s6c_review_current(pol,'MESURE_QA',b) then raise exception 'Review not active';end if;
 perform public.schoolnet_s6c_policy_command(s,y.id,pol,gen_random_uuid(),'revoke_review','Mandat retiré',true,null,null,'MESURE_QA',b);
 if schoolnet_private.s6c_review_current(pol,'MESURE_QA',b) then raise exception 'Review still active';end if;
 perform public.schoolnet_s6c_policy_command(s,y.id,pol,gen_random_uuid(),'allow_family','Permission documentée',true);
 if not exists(select 1 from schoolnet_private.s6d_policy_permissions where policy_id=pol and revoked_at is null and approved_by=a::text) then raise exception 'Permission audit';end if;
 perform public.schoolnet_s6c_policy_command(s,y.id,pol,gen_random_uuid(),'revoke_family','Permission retirée',true);
 if exists(select 1 from schoolnet_private.s6d_policy_permissions where policy_id=pol and revoked_at is null) then raise exception 'Permission still active';end if;
 perform public.schoolnet_s6c_policy_command(s,y.id,pol,gen_random_uuid(),'revoke_delegation','Mandat retiré',true,null,null,'MESURE_QA',b);
 if schoolnet_private.s6c_delegation_current(pol,'MESURE_QA',b) then raise exception 'Delegation still active';end if;
 perform public.schoolnet_s6c_policy_command(s,y.id,pol,gen_random_uuid(),'revoke','Règlement retiré',true);
 if schoolnet_private.s6c_delegation_current(pol,'MESURE_QA',a) or exists(select 1 from schoolnet_private.s6c_policy_versions where id=pol and state='active') then raise exception 'Policy still active';end if;
 x:=public.schoolnet_s6c_policy_context(s,y.id);
 if not exists(select 1 from jsonb_array_elements(x->'policies') p where p->>'id'=pol::text and p->>'state'='revoked' and jsonb_array_length(p->'events')>=8) then raise exception 'Journal missing';end if;
 if exists(select 1 from schoolnet_private.s6c_decisions) or exists(select 1 from schoolnet_private.s6d_notices) then raise exception 'Automatic disciplinary action';end if;
 insert into qa_autonomy values('Discipline: local review, family, delegation and regulation revocations effective and audited; no sanctions or notices');
end $qa$;
select count(*) passed,array_agg(label order by label) checks from qa_autonomy;
