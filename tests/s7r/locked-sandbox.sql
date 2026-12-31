-- Run only after candidate migration inside an isolated ROLLBACK transaction.
create temp table s7r_result(label text primary key) on commit drop;
do $qa$
declare f record; n int; dummy uuid:='00000000-0000-4000-8000-000000000001'; args text; q text; p jsonb; pdf bytea; school uuid; yr uuid;
begin
 if (select count(*) from pg_class c join pg_namespace x on x.oid=c.relnamespace where x.nspname='schoolnet_finance_real' and c.relkind='r' and c.relrowsecurity)<>10 then raise exception 'RLS count';end if;
 insert into s7r_result values('10 private RLS tables');
 if exists(select 1 from pg_class c join pg_namespace x on x.oid=c.relnamespace cross join (values('anon'),('authenticated'),('service_role')) as roles(role) where x.nspname='schoolnet_finance_real' and c.relkind='r' and has_table_privilege(roles.role,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')) then raise exception 'Direct table grants';end if;
 insert into s7r_result values('Direct table grants closed');
 if exists(select 1 from pg_class c join pg_namespace x on x.oid=c.relnamespace cross join (values('anon'),('authenticated'),('service_role')) as roles(role) where x.nspname='schoolnet_finance_real' and c.relkind='S' and has_sequence_privilege(roles.role,c.oid,'USAGE,SELECT,UPDATE')) then raise exception 'Sequence grants';end if;
 insert into s7r_result values('Numbering sequence private');
 if exists(select 1 from pg_proc p join pg_namespace x on x.oid=p.pronamespace cross join (values('anon'),('authenticated'),('service_role')) as roles(role) where x.nspname='schoolnet_finance_real' and has_function_privilege(roles.role,p.oid,'EXECUTE')) then raise exception 'Private function grants';end if;
 insert into s7r_result values('Private functions not directly executable');
 for f in select p.oid, p.proname,p.prosecdef, p.proconfig, p.proargtypes from pg_proc p join pg_namespace x on x.oid=p.pronamespace where x.nspname='public' and p.proname like 'schoolnet_real_s7%' loop
  if f.prosecdef or not 'search_path=pg_catalog'=any(f.proconfig) or not has_function_privilege('authenticated',f.oid,'EXECUTE') or has_function_privilege('anon',f.oid,'EXECUTE') or has_function_privilege('service_role',f.oid,'EXECUTE') then raise exception 'RPC ACL %',f.proname;end if;
  select string_agg(case when x::regtype::text='uuid' then quote_literal(dummy::text)||'::uuid' when x::regtype::text='text' then quote_literal('x')||'::text' when x::regtype::text='jsonb' then quote_literal('[]')||'::jsonb' when x::regtype::text='boolean' then 'true' when x::regtype::text='date' then quote_literal('2026-12-30')||'::date' else '0::'||x::regtype::text end,',' order by ord) into args from unnest(f.proargtypes::oid[]) with ordinality a(x,ord);
  q:=format('select public.%I(%s)',f.proname,coalesce(args,''));
  begin execute q;raise exception 'Default-open %',f.proname;exception when insufficient_privilege then insert into s7r_result values('Locked '||f.proname);end;
 end loop;
 if (select count(*) from s7r_result where label like 'Locked %')<>16 then raise exception 'RPC count';end if;
 if exists(select 1 from pg_proc p join pg_namespace x on x.oid=p.pronamespace where x.nspname in('schoolnet_finance_real','schoolnet_finance_real_rpc') and p.prosrc ~ 'schoolnet_private\.s7|public\.schoolnet_s7') then raise exception 'Cross ledger reference';end if;
 insert into s7r_result values('No TEST ledger dependency');
 -- A scope cannot be approved merely by flipping enabled. No real school data is created or modified.
 select id into strict school from public.schoolnet_schools where status='active' limit 1;
 select id into strict yr from public.school_years where is_current limit 1;
 begin insert into schoolnet_finance_real.scopes(school_id,school_year_id,enabled) values(school,yr,true);raise exception 'Scope permitted without approval';exception when check_violation then insert into s7r_result values('Approval mandatory even for owner-created scope');end;
 p:=jsonb_build_array(jsonb_build_object('code','SCOLARITE','label','Scolarité','gross',100000,'discount',10000,'discount_reason','Remise approuvée','installments',jsonb_build_array(jsonb_build_object('due_on','2026-12-30','amount',90000))));
 if (schoolnet_finance_real.s7a_normalize(p,'2026-09-01','2027-07-31')->0->>'gross')::int<>100000 then raise exception 'Normalizer';end if;
 insert into s7r_result values('Integer XOF and schedule normalizer');
 begin perform schoolnet_finance_real.s7a_normalize(jsonb_set(p,'{0,code}','"TEST_SCOLARITE"'),'2026-09-01','2027-07-31');raise exception 'TEST fee accepted';exception when invalid_parameter_value then insert into s7r_result values('TEST fee rejected');end;
 begin perform schoolnet_finance_real.s7a_normalize(jsonb_set(p,'{0,label}','"Simulation test"'),'2026-09-01','2027-07-31');raise exception 'TEST label accepted';exception when invalid_parameter_value then insert into s7r_result values('TEST label rejected');end;
 begin perform schoolnet_finance_real.s7a_normalize(jsonb_set(p,'{0,installments,0,amount}','90001'),'2026-09-01','2027-07-31');raise exception 'Unbalanced schedule accepted';exception when invalid_parameter_value then insert into s7r_result values('Unbalanced schedule denied');end;
 p:=jsonb_build_object('document_mode','real','school_name','FICTIF RECETTE NON VALABLE','school_code','QA-ONLY','school_year','2026-2027','student_name','PERSONNE SYNTHÉTIQUE','enrollment_number','QA-ONLY','class_name','6e','method_label','Espèces','received_on','30/12/2026','reference','QA-ONLY','payment_id',dummy,'issued_on','30/12/2026','issuer_name','RECETTE ISOLÉE','signer_title','Responsable d’établissement','amount',25000,'currency','XOF','fees',jsonb_build_array(jsonb_build_object('code','SCOLARITE','label','Scolarité','amount',25000)));
 pdf:=schoolnet_finance_real.s7d_render('REC-REAL-0000000000',p);
 if convert_from(substring(pdf from 1 for 8),'UTF8')<>'%PDF-1.4' or octet_length(pdf)<500 or position(encode(convert_to('Signature manuscrite du responsable :','WIN1252'),'hex')::bytea in pdf)=0 then raise exception 'PDF signature format';end if;
 insert into s7r_result values('Real internal PDF rendered in memory with signature line');
 begin perform schoolnet_finance_real.s7d_render('REC-TEST-0000000000',p);raise exception 'TEST receipt accepted';exception when invalid_parameter_value then insert into s7r_result values('TEST receipt number rejected');end;
 begin perform schoolnet_finance_real.s7d_render('REC-REAL-0000000000',p||jsonb_build_object('document_mode','pilot_test'));raise exception 'TEST snapshot accepted';exception when invalid_parameter_value then insert into s7r_result values('TEST document snapshot rejected');end;
 if (select is_called from schoolnet_finance_real.s7d_receipt_seq) then raise exception 'Sequence consumed';end if;
 insert into s7r_result values('Real sequence not consumed by rendering');
 for f in select relname from pg_class c join pg_namespace x on x.oid=c.relnamespace where x.nspname='schoolnet_finance_real' and c.relkind='r' loop
  execute format('select count(*) from schoolnet_finance_real.%I',f.relname) into n;
  if n<>0 then raise exception 'Unexpected seed %',f.relname;end if;
 end loop;
 insert into s7r_result values('All 10 real tables empty');
end $qa$;
select count(*) as passed,array_agg(label order by label) as checks from s7r_result;
