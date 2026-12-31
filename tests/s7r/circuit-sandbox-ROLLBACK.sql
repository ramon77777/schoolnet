-- Sandbox only: simulate actor/session/registry through temporary data, without modifying Auth,
-- real school assignments, profiles, inscriptions or existing TEST ledger.
begin;
do $sandbox_only$ begin
 if to_regclass('public.student_enrollments') is not null then raise exception 'SANDBOX ONLY: existing official registry';end if;
 if exists(select 1 from schoolnet_finance_real.scopes) then raise exception 'SANDBOX ONLY: real financial scope already exists';end if;
end $sandbox_only$;
create temp table qa_actor(actor uuid, actor_role text, session_id uuid);
create temp table qa_memberships(school_id uuid,user_id uuid,member_role text,status text,revoked_at timestamptz);
create temp table qa_sessions(id uuid,user_id uuid,not_after timestamptz);
create temp table qa_enrollments(id uuid,enrollment_number text,student_id uuid,school_year_id uuid,class_id uuid,status text);
create temp table qa_assignments(school_id uuid,school_year_id uuid,class_id uuid,student_id uuid,status text,revoked_at timestamptz);
create temp table qa_results(label text primary key);
-- Rewrite only definitions in the newly staged private real namespaces inside this transaction.
-- No persistent function changes: ROLLBACK restores the exact candidate.
do $sim$
declare p record; definition text;
begin
 for p in select proc.oid from pg_proc proc join pg_namespace n on n.oid=proc.pronamespace where n.nspname in ('schoolnet_finance_real','schoolnet_finance_real_rpc') loop
  definition:=pg_get_functiondef(p.oid);
  definition:=replace(definition,'schoolnet_private.s6a_actor_role()','(select actor_role from pg_temp.qa_actor)');
  definition:=replace(definition,'auth.uid()','(select actor from pg_temp.qa_actor)');
  definition:=replace(definition,'auth.jwt()->>''session_id''','(select session_id::text from pg_temp.qa_actor)');
  definition:=replace(definition,'auth.sessions','pg_temp.qa_sessions');
  definition:=replace(definition,'public.schoolnet_school_memberships','pg_temp.qa_memberships');
  definition:=replace(definition,'public.schoolnet_school_student_class_assignments','pg_temp.qa_assignments');
  definition:=replace(definition,'public.student_enrollments','pg_temp.qa_enrollments');
  if definition<>pg_get_functiondef(p.oid) then execute definition;end if;
 end loop;
end $sim$;
alter sequence schoolnet_finance_real.s7d_receipt_seq restart with 1;
do $qa$
declare a uuid; u uuid; s uuid; yr public.school_years%rowtype; cl public.classes%rowtype;
 sid uuid:=gen_random_uuid(); e uuid:=gen_random_uuid(); t uuid:=gen_random_uuid(); c uuid; p uuid; op uuid:=gen_random_uuid(); po uuid:=gen_random_uuid(); repl uuid; items jsonb; x jsonb; payment jsonb; receipt jsonb; download jsonb; oldclaim jsonb; pd date:=(now() at time zone 'Africa/Abidjan')::date; scope_id uuid:=gen_random_uuid();
begin
 select id into strict a from public.profiles where role::text='admin' limit 1;
 select id into strict u from public.profiles where role::text='student' limit 1;
 select c0.* into strict cl from public.classes c0 join public.school_years y on y.id=c0.school_year_id and y.is_current join public.schoolnet_schools s0 on s0.id=c0.school_id and s0.status='active' where c0.learning_context='school' limit 1;
 s:=cl.school_id; select * into strict yr from public.school_years where id=cl.school_year_id;
 insert into qa_actor values(a,'school_admin',sid);
 insert into qa_memberships values(s,a,'school_admin','active',null),(s,u,'student','active',null);
 insert into qa_sessions values(sid,a,now()+interval '1 hour');
 insert into qa_enrollments values(e,'QA-ISOLATED-001',u,yr.id,cl.id,'active');
 insert into qa_assignments values(s,yr.id,cl.id,u,'active',null);
 if jsonb_array_length(public.schoolnet_real_s7a_context()->'schools')<>0 then raise exception 'Unapproved scope';end if;
 begin perform public.schoolnet_real_s7b_list(s,yr.id,'eligible');raise exception 'Unapproved school';exception when insufficient_privilege then null;end;
 insert into qa_results values('Unapproved scope invisible and blocked');
 insert into schoolnet_finance_real.scopes(school_id,school_year_id,enabled,approval_reference,signer_title,approved_by,approved_at) values(s,yr.id,true,'Simulation isolée annulée','Responsable d’établissement',a,now());
 if jsonb_array_length(public.schoolnet_real_s7a_context()->'schools')<>1 or jsonb_array_length(public.schoolnet_real_s7b_list(s,yr.id,'eligible')->'rows')<>1 then raise exception 'Approved scope';end if;
 insert into qa_results values('Explicit school/year role and official eligibility');
 begin perform public.schoolnet_real_s7b_preview(s,yr.id,e);raise exception 'Missing tariff';exception when sqlstate 'PT409' then null;end;
 insert into qa_results values('No claim without active tariff');
 items:=jsonb_build_array(jsonb_build_object('code','SCOLARITE','label','Scolarité','gross',110000,'discount',10000,'discount_reason','Remise autorisée','installments',jsonb_build_array(jsonb_build_object('due_on',yr.starts_on,'amount',50000),jsonb_build_object('due_on',yr.ends_on,'amount',50000))));
 perform public.schoolnet_real_s7a_command(s,yr.id,cl.level_id,t,gen_random_uuid(),'create',0,items,'Recette isolée');
 begin perform public.schoolnet_real_s7b_preview(s,yr.id,e);raise exception 'Draft tariff accepted';exception when sqlstate 'PT409' then null;end;
 perform public.schoolnet_real_s7a_command(s,yr.id,cl.level_id,t,gen_random_uuid(),'publish',1,null,'Recette isolée');
 x:=public.schoolnet_real_s7b_preview(s,yr.id,e);
 if x#>>'{tariff,net_total}'<>'100000' then raise exception 'Tariff net';end if;
 insert into qa_results values('Tariff draft/publish and correct 100000 XOF net');
 oldclaim:=public.schoolnet_real_s7b_issue(s,yr.id,e,t,op,'Validation isolée');c:=(oldclaim->>'id')::uuid;
 if oldclaim->>'net_total'<>'100000' or public.schoolnet_real_s7b_issue(s,yr.id,e,t,op,'Validation isolée') is distinct from oldclaim then raise exception 'Claim idempotency';end if;
 begin perform public.schoolnet_real_s7b_issue(s,yr.id,e,t,gen_random_uuid(),'Duplicata');raise exception 'duplicate claim';exception when sqlstate 'PT409' then null;end;
 insert into qa_results values('Official claim, replay idempotency and duplicate blocked');
 begin perform public.schoolnet_real_s7c_record(s,yr.id,c,100001,'cash',null,pd,0,gen_random_uuid(),true);raise exception 'Overpay';exception when sqlstate 'PT409' then null;end;
 begin perform public.schoolnet_real_s7c_record(s,yr.id,c,25000,'mobile_money','TEST-123',pd,0,gen_random_uuid(),true);raise exception 'TEST pay ref';exception when invalid_parameter_value then null;end;
 insert into qa_results values('Overpayment and TEST reference rejected');
 payment:=public.schoolnet_real_s7c_record(s,yr.id,c,25000,'mobile_money','QA-ISOLATED-REF',pd,0,po,true);p:=(payment->>'id')::uuid;
 if payment is distinct from public.schoolnet_real_s7c_record(s,yr.id,c,25000,'mobile_money','QA-ISOLATED-REF',pd,0,po,true) then raise exception 'Payment idempotency';end if;
 x:=public.schoolnet_real_s7c_get(s,yr.id,c);
 if x#>>'{claim,paid_total}'<>'25000' or x#>>'{claim,balance}'<>'75000' then raise exception 'Payment balance';end if;
 insert into qa_results values('Payment, replay idempotency, XOF allocation and balance');
 receipt:=public.schoolnet_real_s7d_issue(s,yr.id,c,p,true); download:=public.schoolnet_real_s7d_download(s,yr.id,c,p);
 if receipt->>'renderer_version'<>'S7R_PDF_REAL_V1' or receipt->>'receipt_number'<>'REC-REAL-0000000001' or encode(extensions.digest(decode(download->>'pdf_base64','base64'),'sha256'),'hex')<>receipt->>'sha256' or public.schoolnet_real_s7d_issue(s,yr.id,c,p,true) is distinct from receipt then raise exception 'Receipt mode/PDF/hash/idempotency';end if;
 insert into qa_results values('Real receipt sequence, hash, download and idempotency');
 x:=public.schoolnet_real_s7e_dashboard(s,yr.id)->'totals';
 if x->>'net'<>'100000' or x->>'paid'<>'25000' or x->>'balance'<>'75000' then raise exception 'Dashboard totals';end if;
 insert into qa_results values('Dashboard totals match ledger');
 perform public.schoolnet_real_s7f_reverse(s,yr.id,c,p,25000,gen_random_uuid(),'Correction isolée',true);
 begin perform public.schoolnet_real_s7d_download(s,yr.id,c,p);raise exception 'Reversed receipt still accessible';exception when sqlstate 'PT409' then null;end;
 x:=public.schoolnet_real_s7f_replace(s,yr.id,c,p,20000,pd,0,gen_random_uuid(),true);repl:=(x->>'id')::uuid;
 if repl=p or x->>'replaces_payment_id'<>p::text then raise exception 'Replacement linkage';end if;
 x:=public.schoolnet_real_s7d_issue(s,yr.id,c,repl,true);
 if x->>'receipt_number'<>'REC-REAL-0000000002' then raise exception 'Second receipt';end if;
 x:=public.schoolnet_real_s7e_dashboard(s,yr.id)->'totals';
 if x->>'paid'<>'20000' or x->>'balance'<>'80000' or x->>'reversal_count'<>'1' then raise exception 'Corrected totals';end if;
 if (select sha256 from schoolnet_finance_real.s7d_receipts where payment_id=p)<>receipt->>'sha256' or public.schoolnet_real_s7b_get(s,c) is distinct from oldclaim then raise exception 'Immutable history';end if;
 insert into qa_results values('Immutable reversal and replacement with separate receipt');
 begin perform public.schoolnet_real_s7e_dashboard(scope_id,yr.id);raise exception 'Other school leak';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_real_s7e_dashboard(s,scope_id);raise exception 'Other year leak';exception when insufficient_privilege then null;end;
 update qa_actor set actor_role='teacher';
 begin perform public.schoolnet_real_s7e_dashboard(s,yr.id);raise exception 'Teacher leak';exception when insufficient_privilege then null;end;
 update qa_actor set actor_role='school_admin';
 update qa_sessions set not_after=now()-interval '1 day';
 begin perform public.schoolnet_real_s7c_record(s,yr.id,c,1,'cash',null,pd,20000,gen_random_uuid(),true);raise exception 'Expired session write';exception when insufficient_privilege then null;end;
 update qa_sessions set not_after=now()+interval '1 hour';
 update qa_memberships set status='revoked',revoked_at=now() where user_id=a;
 begin perform public.schoolnet_real_s7d_download(s,yr.id,c,repl);raise exception 'Revoked member read';exception when insufficient_privilege then null;end;
 update qa_memberships set status='active',revoked_at=null where user_id=a;
 update schoolnet_finance_real.scopes set enabled=false where school_id=s and school_year_id=yr.id;
 begin perform public.schoolnet_real_s7d_download(s,yr.id,c,repl);raise exception 'Revoked scope read';exception when insufficient_privilege then null;end;
 begin perform public.schoolnet_real_s7c_record(s,yr.id,c,1,'cash',null,pd,20000,gen_random_uuid(),true);raise exception 'Revoked scope write';exception when insufficient_privilege then null;end;
 insert into qa_results values('Cross-school/year, wrong role, expired session, revoked membership and scope blocked');
end $qa$;
select count(*) passed,array_agg(label order by label) checks from qa_results;
rollback;
