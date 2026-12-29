-- Run only in SCHOOLNET sandbox transaction; always ROLLBACK after this script.
-- Synthetic subjects/users in the existing active-year/level/catalog, no enrollment writes.
create temporary table s6c_qa_result(label text primary key,checks integer not null);
do $qa$
declare
 u uuid[]:=array(select ('6c000000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid from generate_series(1,10) i);
 ss uuid[]:=array(select ('6c000001-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid from generate_series(1,10) i);
 sch uuid[]:=array['6c000002-0000-4000-8000-000000000001'::uuid,'6c000002-0000-4000-8000-000000000002'::uuid];
 cl uuid[]:=array['6c000003-0000-4000-8000-000000000001'::uuid,'6c000003-0000-4000-8000-000000000002'::uuid];
 sa uuid[]:=array['6c000004-0000-4000-8000-000000000001'::uuid,'6c000004-0000-4000-8000-000000000002'::uuid];
 inc uuid:='6c000005-0000-4000-8000-000000000001';
 inc2 uuid:='6c000005-0000-4000-8000-000000000002';
 roles text[]:=array['teacher','teacher','school_admin','school_admin','student','student','parent','admin','teacher','school_admin'];
 y public.school_years%rowtype; lvl bigint; subj uuid[]:=array['6c000006-0000-4000-8000-000000000001'::uuid,'6c000006-0000-4000-8000-000000000002'::uuid]; d date; i int; n int:=0; j jsonb; status_text text;
 op uuid[]:=array(select ('6c000007-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,20) k);
 ev uuid[]:=array(select ('6c000008-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,3) k);
 fact_hash text; original_hash text;
begin
 select * into strict y from public.school_years where is_current;
 select id into strict lvl from public.levels order by id limit 1;
 d:=greatest(y.starts_on,least(current_date,y.ends_on));
 for i in 1..10 loop
  insert into auth.users(id,email,email_confirmed_at,role,aud,created_at,updated_at) values(u[i],'s6c-qa-'||i||'@example.invalid',now(),'authenticated','authenticated',now(),now());
  insert into public.profiles(id,role,full_name) values(u[i],roles[i]::public.user_role,'S6C SYNTHETIQUE '||i) on conflict(id) do update set role=excluded.role,full_name=excluded.full_name;
  insert into auth.sessions(id,user_id,created_at,updated_at,not_after) values(ss[i],u[i],now(),now(),now()+interval '1 day');
 end loop;
 insert into public.schoolnet_schools(id,code,name,status,created_by) values(sch[1],'S6C-QA-A','S6C QA Ecole A','active',u[8]),(sch[2],'S6C-QA-B','S6C QA Ecole B','active',u[8]);
 insert into public.academic_subjects(id,code,name,school_id,created_by) values(subj[1],'S6CQA-A','QA matière A',sch[1],u[8]),(subj[2],'S6CQA-B','QA matière B',sch[2],u[8]);
 insert into public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id)
 values(cl[1],lvl,'S6C QA Classe A',y.name,y.id,'school',sch[1]),(cl[2],lvl,'S6C QA Classe B',y.name,y.id,'school',sch[2]);
 insert into public.schoolnet_school_memberships(school_id,user_id,member_role,assigned_by) values
 (sch[1],u[1],'teacher',u[8]),(sch[1],u[2],'teacher',u[8]),(sch[1],u[3],'school_admin',u[8]),(sch[2],u[4],'school_admin',u[8]),(sch[1],u[5],'student',u[8]),(sch[2],u[6],'student',u[8]),(sch[2],u[9],'teacher',u[8]),(sch[1],u[10],'school_admin',u[8]);
 insert into public.schoolnet_school_student_class_assignments(id,school_id,class_id,school_year_id,student_id,assigned_by) values
 (sa[1],sch[1],cl[1],y.id,u[5],u[8]),(sa[2],sch[2],cl[2],y.id,u[6],u[8]);
 insert into public.schoolnet_school_teacher_subject_assignments(school_id,class_id,school_year_id,teacher_id,subject_id,assigned_by) values
 (sch[1],cl[1],y.id,u[1],subj[1],u[8]),(sch[1],cl[1],y.id,u[2],subj[1],u[8]),(sch[2],cl[2],y.id,u[9],subj[2],u[8]);
 -- Direct permissions, RPC ACL and explicit hardened search_path.
 if (select count(*) from pg_class c join pg_namespace ns on ns.oid=c.relnamespace
  where ns.nspname='schoolnet_private' and c.relname in ('s6c_instructions','s6c_instruction_events') and c.relrowsecurity)<>2 then raise exception 'RLS missing';end if;n:=n+1;
 if exists(select 1 from (values('authenticated'),('anon'),('service_role')) a(r)
 cross join (values('schoolnet_private.s6c_instructions'),('schoolnet_private.s6c_instruction_events')) t(tbl)
 where has_table_privilege(a.r,t.tbl,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')) then raise exception 'Direct ACL';end if;n:=n+1;
 if (select count(*) from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace where ns.nspname='public' and p.proname in ('schoolnet_s6c_get','schoolnet_s6c_command')
  and p.prosecdef and 'search_path=pg_catalog'=any(p.proconfig)
  and not has_function_privilege('anon',p.oid,'EXECUTE') and not has_function_privilege('service_role',p.oid,'EXECUTE') and has_function_privilege('authenticated',p.oid,'EXECUTE'))<>2 then raise exception 'RPC ACL';end if;n:=n+1;
 -- Real 6.B commands create the cases; only a taken-in-charge case qualifies.
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ss[1])::text,true);perform set_config('request.jwt.claim.sub',u[1]::text,true);
 execute 'set local role authenticated';
 perform public.schoolnet_s6b_command('create',inc,null,sa[1],d,'Fait initial distinct (TEST)');
 perform public.schoolnet_s6b_command('submit',inc,1);
 begin perform public.schoolnet_s6c_get(inc);raise exception 'Reporter read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'open',op[1],0);raise exception 'Reporter open';exception when insufficient_privilege then n:=n+1;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 begin perform public.schoolnet_s6c_get(inc);raise exception 'Before assignment read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'open',op[1],0);raise exception 'Before assignment open';exception when insufficient_privilege then n:=n+1;end;
 perform public.schoolnet_s6b_command('take_charge',inc,2,null,null,null,null,'moderate');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[9],'role','authenticated','session_id',ss[9])::text,true);perform set_config('request.jwt.claim.sub',u[9]::text,true);
 perform public.schoolnet_s6b_command('create',inc2,null,sa[2],d,'Autre établissement (TEST)');
 perform public.schoolnet_s6b_command('submit',inc2,1);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[4],'role','authenticated','session_id',ss[4])::text,true);perform set_config('request.jwt.claim.sub',u[4]::text,true);
 perform public.schoolnet_s6b_command('take_charge',inc2,2,null,null,null,null,'low');
 perform public.schoolnet_s6c_command(inc2,'open',op[1],0);
 execute 'reset role';
 select md5(to_jsonb(t)::text) into fact_hash from schoolnet_private.s6b_incidents t where id=inc;
 -- Synthetic metadata ONLY, no Storage object or upload. Validate link scope and state.
 insert into schoolnet_private.s6b_incident_evidence(id,incident_id,uploader_id,operation_id,label,mime,byte_size,sha256,state,ready_at)
 values(ev[1],inc,u[3],op[15],'TEST.pdf','application/pdf',33,repeat('a',64),'ready',now()),
 (ev[2],inc2,u[4],op[15],'TEST autre.pdf','application/pdf',33,repeat('b',64),'ready',now()),
 (ev[3],inc,u[3],op[16],'TEST attente.pdf','application/pdf',33,repeat('c',64),'reserved',null);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 execute 'set local role authenticated';
 j:=public.schoolnet_s6c_get(inc);if j is distinct from '{"instruction":null,"events":[],"total":0}'::jsonb then raise exception 'Initial';end if;n:=n+1;
 begin perform public.schoolnet_s6c_get(inc2);raise exception 'Other school';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_get(gen_random_uuid());raise exception 'Unknown ID';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_get(inc,101);raise exception 'Oversized page';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_get(inc,1,-1);raise exception 'Negative offset';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'open',op[1],1);raise exception 'Wrong opening version';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[2],0,'account','Source TEST',d,'Déclaration TEST');raise exception 'Unopened write';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'open',op[1],0,null,null,null,'Extra');raise exception 'Unexpected field';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'open',null,0);raise exception 'No op';exception when invalid_parameter_value then n:=n+1;end;
 j:=public.schoolnet_s6c_command(inc,'open',op[1],0);if j->>'state' is distinct from 'collecting' or (j->>'row_version')::int<>1 then raise exception 'Open';end if;n:=n+1;
 j:=public.schoolnet_s6c_command(inc,'open',op[1],0);if j->>'replayed' is distinct from 'true' then raise exception 'Replay open';end if;n:=n+1;
 begin perform public.schoolnet_s6c_command(inc,'open',op[9],0);raise exception 'Duplicate case';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'mark_ready',op[9],1);raise exception 'Empty ready';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'resume',op[9],1,null,null,null,null,null,null,'Motif');raise exception 'Resume collecting';exception when invalid_parameter_value then n:=n+1;end;
 -- Forbidden decision actions: no sanction, proposal, publication, deletion or appeal entry.
 foreach status_text in array array['sanction','decide','propose','publish','delete','contest','close'] loop
  begin perform public.schoolnet_s6c_command(inc,status_text,op[9],1);raise exception 'Unexpected action %',status_text;exception when invalid_parameter_value then n:=n+1;end;
 end loop;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],1,'sanction','Source TEST',d,'Déclaration TEST');raise exception 'Invalid element kind';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],1,'account',null,d,'Déclaration TEST');raise exception 'Missing source';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],1,'account',E'\t\n\t',d,'Déclaration TEST');raise exception 'Blank source';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],1,'account','Source TEST',d,E'\t\n\t');raise exception 'Blank text';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],1,'account','Source TEST',d,repeat('a',3001));raise exception 'Oversized text';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],1,'account','Source TEST',current_date+1,'Future');raise exception 'Future date';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],1,'account','Source TEST',d-1,'Before fact');raise exception 'Before incident';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],1,'document_review','Source TEST',d,'Other piece',ev[2]);raise exception 'Cross-incident link';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],1,'document_review','Source TEST',d,'Pending piece',ev[3]);raise exception 'Pending link';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],1,'document_review','Source TEST',d,'Unknown piece',gen_random_uuid());raise exception 'Unknown piece';exception when sqlstate 'PT409' then n:=n+1;end;
 j:=public.schoolnet_s6c_command(inc,'add_element',op[2],1,'document_review',' Document TEST ',d,' Lecture initiale TEST ',ev[1]);if (j->>'event_version')::int<>2 then raise exception 'Add';end if;n:=n+1;
 j:=public.schoolnet_s6c_command(inc,'add_element',op[2],1,'document_review','Document TEST',d,'Lecture initiale TEST',ev[1]);if j->>'replayed' is distinct from 'true' then raise exception 'Replay add';end if;n:=n+1;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[2],1,'document_review','Document TEST',d,'Different text',ev[1]);raise exception 'Operation collision';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],1,'account','Source TEST',d,'Stale');raise exception 'Stale version';exception when sqlstate 'PT409' then n:=n+1;end;
 j:=public.schoolnet_s6c_get(inc,1,0);
 if j->>'total' is distinct from '2' or jsonb_array_length(j->'events')<>1 or j->'events'->0->>'body' is distinct from 'Lecture initiale TEST' or j->'events'->0->>'evidence_state' is distinct from 'ready' or j->'events'->0->>'recorded_by' is distinct from u[3]::text then raise exception 'Read element';end if;n:=n+1;
 if public.schoolnet_s6c_get(inc,1,1)->'events'->0->>'action' is distinct from 'open' then raise exception 'Pagination';end if;n:=n+1;
 if public.schoolnet_s6c_get(inc,1,2)->'events' is distinct from '[]'::jsonb then raise exception 'End page';end if;n:=n+1;
 execute 'reset role';
 select md5(to_jsonb(t)::text) into original_hash from schoolnet_private.s6c_instruction_events t where incident_id=inc and row_version=2;
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_command(inc,'correct_element',op[9],2,'document_review','Doc TEST',d,'Correction',ev[1],2);raise exception 'No reason';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'correct_element',op[9],2,'document_review','Doc TEST',d,'Correction',ev[1],99,'Erreur de saisie');raise exception 'Wrong target';exception when sqlstate 'PT409' then n:=n+1;end;
 j:=public.schoolnet_s6c_command(inc,'correct_element',op[3],2,'document_review','Doc TEST',d,'Correction TEST',ev[1],2,'Erreur de saisie');if (j->>'row_version')::int<>3 then raise exception 'Correction';end if;n:=n+1;
 begin perform public.schoolnet_s6c_command(inc,'correct_element',op[9],3,'document_review','Doc TEST',d,'Another correction',ev[1],2,'Motif TEST');raise exception 'Forked correction';exception when sqlstate 'PT409' then n:=n+1;end;
 j:=public.schoolnet_s6c_get(inc);if j->'events'->1->>'superseded' is distinct from 'true' or j->'events'->0->>'supersedes_version' is distinct from '2' or j->'events'->1->>'body' is distinct from 'Lecture initiale TEST' then raise exception 'Correction provenance';end if;n:=n+1;
 j:=public.schoolnet_s6c_command(inc,'mark_ready',op[4],3);if j->>'state' is distinct from 'ready_for_review' then raise exception 'Ready';end if;n:=n+1;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],4,'account','Source TEST',d,'Locked');raise exception 'Ready edit';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'resume',op[9],4);raise exception 'No reopen reason';exception when invalid_parameter_value then n:=n+1;end;
 j:=public.schoolnet_s6c_command(inc,'resume',op[5],4,null,null,null,null,null,null,'Complément à recueillir');if j->>'state' is distinct from 'collecting' then raise exception 'Resume';end if;n:=n+1;
 j:=public.schoolnet_s6c_command(inc,'add_element',op[6],5,'account','Entretien TEST',d,'Déclaration rapportée, non vérifiée');if (j->>'row_version')::int<>6 then raise exception 'Account';end if;n:=n+1;
 if public.schoolnet_s6c_get(inc)->'events'->0->>'element_kind' is distinct from 'account' then raise exception 'Account kind';end if;n:=n+1;
 -- Existing 6.B withdrawal controls continue to govern the referenced document.
 perform public.schoolnet_s6b_evidence_withdraw(inc,ev[1]);
 if public.schoolnet_s6c_get(inc)->'events'->3->>'evidence_state' is distinct from 'withdrawn' then raise exception 'Withdrawn status stale';end if;n:=n+1;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],6,'document_review','Source TEST',d,'Retired link',ev[1]);raise exception 'Withdrawn link';exception when sqlstate 'PT409' then n:=n+1;end;
 -- Reporter, same-class teacher, other-school admin, students, parent, superadmin,
 -- other-school teacher and same-school nonassigned manager: read/write/replay all denied.
 foreach i in array array[1,2,4,5,6,7,8,9,10] loop
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u[i],'role','authenticated','session_id',ss[i])::text,true);perform set_config('request.jwt.claim.sub',u[i]::text,true);
  begin perform public.schoolnet_s6c_get(inc);raise exception 'Other role read %',i;exception when insufficient_privilege then n:=n+1;end;
  begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],6,'account','Source TEST',d,'Unauthorized');raise exception 'Other role write %',i;exception when insufficient_privilege then n:=n+1;end;
  begin perform public.schoolnet_s6c_command(inc,'open',op[1],0);raise exception 'Other role replay %',i;exception when insufficient_privilege then n:=n+1;end;
 end loop;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ss[1])::text,true);perform set_config('request.jwt.claim.sub',u[1]::text,true);
 if public.schoolnet_s6b_list()::text like '%Lecture initiale TEST%' or public.schoolnet_s6b_history(inc)::text like '%Correction TEST%' then raise exception '6B legacy leakage';end if;n:=n+1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[4])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 begin perform public.schoolnet_s6c_get(inc);raise exception 'Mismatched session';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 update auth.sessions set not_after=now()-interval '1 minute' where id=ss[3];
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_get(inc);raise exception 'Expired read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'open',op[1],0);raise exception 'Expired replay';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 update auth.sessions set not_after=now()+interval '1 day' where id=ss[3];
 update public.schoolnet_school_memberships set status='revoked',revoked_at=now() where school_id=sch[1] and user_id=u[3];
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_get(inc);raise exception 'Revoked read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'add_element',op[9],6,'account','Source TEST',d,'Revoked');raise exception 'Revoked write';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 update public.schoolnet_school_memberships set status='active',revoked_at=null where school_id=sch[1] and user_id=u[3];
 update public.schoolnet_school_student_class_assignments set status='revoked',revoked_at=now() where id=sa[1];
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_get(inc);raise exception 'Transferred read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'mark_ready',op[9],6);raise exception 'Transferred write';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 if (select md5(to_jsonb(t)::text) from schoolnet_private.s6b_incidents t where id=inc) is distinct from fact_hash then raise exception 'Fact modified';end if;n:=n+1;
 if (select md5(to_jsonb(t)::text) from schoolnet_private.s6c_instruction_events t where incident_id=inc and row_version=2) is distinct from original_hash then raise exception 'Original element modified';end if;n:=n+1;
 if (select count(*) from schoolnet_private.s6c_instruction_events where incident_id=inc)<>6 or (select row_version from schoolnet_private.s6c_instructions where incident_id=inc)<>6 then raise exception 'Audit count or failed command wrote';end if;n:=n+1;
 if (select count(*) from schoolnet_private.s6b_incident_events where incident_id=inc)<>3 then raise exception '6B audit modified';end if;n:=n+1;
 insert into s6c_qa_result values('6.C.1 SQL sandbox — rollback only',n);
end $qa$;
select * from s6c_qa_result;
