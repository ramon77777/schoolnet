-- Run only in SCHOOLNET sandbox transaction; always ROLLBACK after this script.
-- Synthetic subjects/users in the existing active-year/level/catalog, no enrollment writes.
create temporary table s6c3_qa_result(label text primary key,checks integer not null);
do $qa$
declare
 u uuid[]:=array(select ('6c300000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid from generate_series(1,11) i);
 ss uuid[]:=array(select ('6c300001-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid from generate_series(1,11) i);
 sch uuid[]:=array['6c300002-0000-4000-8000-000000000001'::uuid,'6c300002-0000-4000-8000-000000000002'::uuid];
 cl uuid[]:=array['6c300003-0000-4000-8000-000000000001'::uuid,'6c300003-0000-4000-8000-000000000002'::uuid];
 sa uuid[]:=array['6c300004-0000-4000-8000-000000000001'::uuid,'6c300004-0000-4000-8000-000000000002'::uuid];
 inc uuid:='6c300005-0000-4000-8000-000000000001';
 inc2 uuid:='6c300005-0000-4000-8000-000000000002';
 roles text[]:=array['teacher','teacher','school_admin','school_admin','student','student','parent','admin','teacher','school_admin','school_admin'];
 y public.school_years%rowtype; lvl bigint; subj uuid[]:=array['6c300006-0000-4000-8000-000000000001'::uuid,'6c300006-0000-4000-8000-000000000002'::uuid]; d date; i int; n int:=0; j jsonb; status_text text;
 op uuid[]:=array(select ('6c300007-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,60) k);
 ev uuid[]:=array(select ('6c300008-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,3) k);
 fact_hash text; original_hash text; decision_hash text; decision_event_hash text;
 inc3 uuid:='6c300005-0000-4000-8000-000000000003';
 inc4 uuid:='6c300005-0000-4000-8000-000000000004';
 inc5 uuid:='6c300005-0000-4000-8000-000000000005';
 inc6 uuid:='6c300005-0000-4000-8000-000000000006';
 pol uuid[]:=array(select ('6c300009-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,3) k);
 measures jsonb:=jsonb_build_array(jsonb_build_object('code','TEST_MEASURE','label','Mesure de recette','authority_label','Autorité de recette','allow_self_decision',true));
 delegates jsonb; other_delegates jsonb; case_id uuid;
begin
 select * into strict y from public.school_years where is_current;
 select id into strict lvl from public.levels order by id limit 1;
 d:=greatest(y.starts_on,least(current_date,y.ends_on));
 for i in 1..11 loop
  insert into auth.users(id,email,email_confirmed_at,role,aud,created_at,updated_at) values(u[i],'s6c3-qa-'||i||'@example.invalid',now(),'authenticated','authenticated',now(),now());
  insert into public.profiles(id,role,full_name) values(u[i],roles[i]::public.user_role,'S6C3 SYNTHETIQUE '||i) on conflict(id) do update set role=excluded.role,full_name=excluded.full_name;
  insert into auth.sessions(id,user_id,created_at,updated_at,not_after) values(ss[i],u[i],now(),now(),now()+interval '1 day');
 end loop;
 insert into public.schoolnet_schools(id,code,name,status,created_by) values(sch[1],'S6C3-QA-A','S6C3 QA Ecole A','active',u[8]),(sch[2],'S6C3-QA-B','S6C3 QA Ecole B','active',u[8]);
 insert into public.academic_subjects(id,code,name,school_id,created_by) values(subj[1],'S6C3QA-A','QA matière A',sch[1],u[8]),(subj[2],'S6C3QA-B','QA matière B',sch[2],u[8]);
 insert into public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id)
 values(cl[1],lvl,'S6C3 QA Classe A',y.name,y.id,'school',sch[1]),(cl[2],lvl,'S6C3 QA Classe B',y.name,y.id,'school',sch[2]);
 insert into public.schoolnet_school_memberships(school_id,user_id,member_role,assigned_by) values
 (sch[1],u[1],'teacher',u[8]),(sch[1],u[2],'teacher',u[8]),(sch[1],u[3],'school_admin',u[8]),(sch[2],u[4],'school_admin',u[8]),(sch[1],u[5],'student',u[8]),(sch[2],u[6],'student',u[8]),(sch[2],u[9],'teacher',u[8]),(sch[1],u[10],'school_admin',u[8]),(sch[1],u[11],'school_admin',u[8]);
 insert into public.schoolnet_school_student_class_assignments(id,school_id,class_id,school_year_id,student_id,assigned_by) values
 (sa[1],sch[1],cl[1],y.id,u[5],u[8]),(sa[2],sch[2],cl[2],y.id,u[6],u[8]);
 insert into public.schoolnet_school_teacher_subject_assignments(school_id,class_id,school_year_id,teacher_id,subject_id,assigned_by) values
 (sch[1],cl[1],y.id,u[1],subj[1],u[8]),(sch[1],cl[1],y.id,u[2],subj[1],u[8]),(sch[2],cl[2],y.id,u[9],subj[2],u[8]);
 -- Access control for the new three tables and both authenticated RPCs.
 if (select count(*) from pg_class c join pg_namespace ns on ns.oid=c.relnamespace where ns.nspname='schoolnet_private'
  and c.relname in ('s6c_review_delegations','s6c_appeals','s6c_appeal_events') and c.relrowsecurity)<>3 then raise exception 'RLS';end if;n:=n+1;
 if exists(select 1 from (values('authenticated'),('anon'),('service_role')) r(role) cross join
 (values('schoolnet_private.s6c_review_delegations'),('schoolnet_private.s6c_appeals'),('schoolnet_private.s6c_appeal_events')) t(tbl)
 where has_table_privilege(r.role,t.tbl,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')) then raise exception 'ACL table';end if;n:=n+1;
 if (select count(*) from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace where ns.nspname='public' and p.proname in ('schoolnet_s6c_appeal_get','schoolnet_s6c_appeal_command')
  and p.prosecdef and 'search_path=pg_catalog'=any(p.proconfig) and not has_function_privilege('anon',p.oid,'EXECUTE')
  and not has_function_privilege('service_role',p.oid,'EXECUTE') and has_function_privilege('authenticated',p.oid,'EXECUTE'))<>2 then raise exception 'RPC ACL';end if;n:=n+1;
 if exists(select 1 from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace where ns.nspname='schoolnet_private' and p.proname like 's6c_review_%'
 and (has_function_privilege('anon',p.oid,'EXECUTE') or has_function_privilege('authenticated',p.oid,'EXECUTE') or has_function_privilege('service_role',p.oid,'EXECUTE'))) then raise exception 'Review configurator exposed';end if;n:=n+1;
 delegates:=jsonb_build_array(
  jsonb_build_object('measure_code','TEST_MEASURE','authority_id',u[3],'delegation_ref','TEST A','valid_from',y.starts_on,'valid_to',y.ends_on),
  jsonb_build_object('measure_code','TEST_MEASURE','authority_id',u[10],'delegation_ref','TEST B','valid_from',y.starts_on,'valid_to',y.ends_on),
  jsonb_build_object('measure_code','TEST_MEASURE','authority_id',u[11],'delegation_ref','TEST C','valid_from',y.starts_on,'valid_to',y.ends_on));
 other_delegates:=jsonb_build_array(jsonb_build_object('measure_code','TEST_MEASURE','authority_id',u[4],'delegation_ref','TEST autre école','valid_from',y.starts_on,'valid_to',y.ends_on));
 perform schoolnet_private.s6c_catalog_draft(pol[1],sch[1],y.id,'TEST règlement A',measures,delegates);
 perform schoolnet_private.s6c_catalog_draft(pol[2],sch[2],y.id,'TEST règlement B',measures,other_delegates);
 perform schoolnet_private.s6c_catalog_control(pol[1],'approve','TEST validation A');
 perform schoolnet_private.s6c_catalog_control(pol[2],'approve','TEST validation B');
 -- Exact prior 6.B/6.C.1/6.C.2 command chain, no direct mutation of decisions.
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ss[1])::text,true);perform set_config('request.jwt.claim.sub',u[1]::text,true);
 execute 'set local role authenticated';
 foreach case_id in array array[inc,inc3,inc4,inc5,inc6] loop
  perform public.schoolnet_s6b_command('create',case_id,null,sa[1],d,'Fait synthétique A');
  perform public.schoolnet_s6b_command('submit',case_id,1);
 end loop;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[9],'role','authenticated','session_id',ss[9])::text,true);perform set_config('request.jwt.claim.sub',u[9]::text,true);
 perform public.schoolnet_s6b_command('create',inc2,null,sa[2],d,'Fait synthétique B');
 perform public.schoolnet_s6b_command('submit',inc2,1);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[4],'role','authenticated','session_id',ss[4])::text,true);perform set_config('request.jwt.claim.sub',u[4]::text,true);
 perform public.schoolnet_s6b_command('take_charge',inc2,2,null,null,null,null,'low');
 perform public.schoolnet_s6c_command(inc2,'open',op[1],0);
 perform public.schoolnet_s6c_command(inc2,'add_element',op[2],1,'account','Source TEST',d,'NOTE PRIVEE B');
 perform public.schoolnet_s6c_command(inc2,'mark_ready',op[3],2);
 perform public.schoolnet_s6c_decision_command(inc2,'propose',op[4],0,'Proposition TEST B',pol[2],'TEST_MEASURE',u[4],3);
 perform public.schoolnet_s6c_decision_command(inc2,'accept',op[5],1,'Décision motivée TEST B');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 foreach case_id in array array[inc,inc3,inc4,inc5,inc6] loop
  perform public.schoolnet_s6b_command('take_charge',case_id,2,null,null,null,null,'moderate');
  perform public.schoolnet_s6c_command(case_id,'open',op[1],0);
  perform public.schoolnet_s6c_command(case_id,'add_element',op[2],1,'account','Source TEST',d,'NOTE PRIVEE A');
  perform public.schoolnet_s6c_command(case_id,'mark_ready',op[3],2);
  perform public.schoolnet_s6c_decision_command(case_id,'propose',op[4],0,'Proposition TEST A',pol[1],'TEST_MEASURE',u[3],3);
  if case_id<>inc4 then perform public.schoolnet_s6c_decision_command(case_id,case when case_id=inc3 then 'reject' else 'accept' end,op[5],1,'Décision motivée TEST A');end if;
 end loop;
 execute 'reset role';
 select md5(to_jsonb(t)::text) into fact_hash from schoolnet_private.s6b_incidents t where id=inc;
 select md5(to_jsonb(t)::text) into original_hash from schoolnet_private.s6c_instructions t where incident_id=inc;
 select md5(string_agg(to_jsonb(t)::text,'|' order by t.incident_id)) into decision_hash from schoolnet_private.s6c_decisions t where t.incident_id in (inc,inc2,inc3,inc4,inc5,inc6);
 select md5(string_agg(to_jsonb(t)::text,'|' order by t.incident_id,t.row_version)) into decision_event_hash from schoolnet_private.s6c_decision_events t where t.incident_id in (inc,inc2,inc3,inc4,inc5,inc6);
 -- Synthetic metadata only, not an upload; exact link checks are server-side.
 insert into schoolnet_private.s6b_incident_evidence(id,incident_id,uploader_id,operation_id,label,mime,byte_size,sha256,state,ready_at)
 values(ev[1],inc,u[3],op[40],'TEST.pdf','application/pdf',33,repeat('a',64),'ready',now()),
 (ev[2],inc2,u[4],op[40],'TEST autre.pdf','application/pdf',33,repeat('b',64),'ready',now()),
 (ev[3],inc,u[3],op[41],'TEST attente.pdf','application/pdf',33,repeat('c',64),'reserved',null);
 execute 'set local role authenticated';
 j:=public.schoolnet_s6c_appeal_get(inc);
 if j->'appeal' is distinct from 'null'::jsonb or j->'eligible_reviewers' is distinct from '[]'::jsonb or j->'decision'->>'state' is distinct from 'accepted' then raise exception 'Initial response';end if;n:=n+1;
 begin perform public.schoolnet_s6c_appeal_get(inc2);raise exception 'Other school';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_get(inc4);raise exception 'Nonfinal decision';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_get(inc,101);raise exception 'Oversized page';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc4,'register',op[6],0,'Motif TEST',1,current_date,'Source TEST','Référence TEST');raise exception 'Nonfinal registration';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'register',op[6],0,'Motif TEST',1,current_date,'Source TEST','Référence TEST');raise exception 'Wrong decision version';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'register',op[6],0,'Motif TEST',2,current_date-1,'Source TEST','Référence TEST');raise exception 'Predecision date';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'register',op[6],0,'Motif TEST',2,current_date+1,'Source TEST','Référence TEST');raise exception 'Future receipt';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'register',op[6],0,'Motif TEST',2,current_date,'Source TEST',' ');raise exception 'Missing source ref';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'register',op[6],0,E'\n\t',2,current_date,'Source TEST','Référence TEST');raise exception 'Blank reason';exception when invalid_parameter_value then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'register',op[6],0,'Motif TEST',2,current_date,'Source TEST','Référence TEST',ev[2]);raise exception 'Cross-case piece';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'register',op[6],0,'Motif TEST',2,current_date,'Source TEST','Référence TEST',ev[3]);raise exception 'Pending piece';exception when sqlstate 'PT409' then n:=n+1;end;
 j:=public.schoolnet_s6c_appeal_command(inc,'register',op[6],0,'Motif de contestation TEST',2,current_date,'Source TEST','Réception TEST',ev[1]);
 if j->>'state' is distinct from 'received' or j->>'row_version' is distinct from '1' then raise exception 'Register without mandate';end if;n:=n+1;
 if public.schoolnet_s6c_appeal_command(inc,'register',op[6],0,'Motif de contestation TEST',2,current_date,'Source TEST','Réception TEST',ev[1])->>'replayed' is distinct from 'true' then raise exception 'Register replay';end if;n:=n+1;
 begin perform public.schoolnet_s6c_appeal_command(inc,'register',op[6],0,'Autre motif TEST',2,current_date,'Source TEST','Réception TEST',ev[1]);raise exception 'UUID collision';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'register',op[7],1,'Second dossier TEST',2,current_date,'Source TEST','Réception TEST');raise exception 'Second dossier';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'assign',op[7],1,'Désignation TEST',null,null,null,null,null,u[10]);raise exception 'Ordinary delegation allowed';exception when insufficient_privilege then n:=n+1;end;
 begin perform schoolnet_private.s6c_review_control(pol[1],'TEST_MEASURE',u[3],'grant','Self grant TEST');raise exception 'Self grant';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 begin perform schoolnet_private.s6c_review_control(pol[1],'TEST_MEASURE',u[4],'grant','Cross-school TEST');raise exception 'Review mandate outside school';exception when insufficient_privilege then n:=n+1;end;
 begin perform schoolnet_private.s6c_review_control(pol[1],'TEST_MEASURE',u[10],'grant',' ');raise exception 'Missing mandate ref';exception when invalid_parameter_value then n:=n+1;end;
 perform schoolnet_private.s6c_review_control(pol[1],'TEST_MEASURE',u[10],'grant','TEST mandat B');
 perform schoolnet_private.s6c_review_control(pol[1],'TEST_MEASURE',u[3],'grant','TEST mandat décisionnaire');
 execute 'set local role authenticated';
 j:=public.schoolnet_s6c_appeal_get(inc);if jsonb_array_length(j->'eligible_reviewers')<>1 or j->'eligible_reviewers'->0->>'authority_id' is distinct from u[10]::text then raise exception 'Eligible authority filter';end if;n:=n+1;
 begin perform public.schoolnet_s6c_appeal_command(inc,'assign',op[7],1,'Auto examen',null,null,null,null,null,u[3]);raise exception 'Self review';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'assign',op[7],1,'Désignation TEST',null,null,null,null,null,u[11]);raise exception 'No review mandate';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'assign',op[7],1,'Désignation TEST',null,null,null,null,null,u[10]);raise exception 'Pending evidence';exception when sqlstate 'PT409' then n:=n+1;end;
 execute 'reset role';
 update schoolnet_private.s6b_incident_evidence set expires_at=now()-interval '1 minute' where id=ev[3];
 execute 'set local role authenticated';
 j:=public.schoolnet_s6c_appeal_command(inc,'append',op[7],1,'Complément initial TEST',null,current_date,'Source TEST','Complément reçu TEST');
 if j->>'row_version' is distinct from '2' then raise exception 'Append';end if;n:=n+1;
 j:=public.schoolnet_s6c_appeal_command(inc,'assign',op[8],2,'Désignation TEST',null,null,null,null,null,u[10]);
 if j->>'state' is distinct from 'assigned' then raise exception 'Assignment';end if;n:=n+1;
 begin perform public.schoolnet_s6c_appeal_command(inc,'append',op[9],3,'Nouvelle déclaration',null,current_date,'Source TEST','Réception TEST');raise exception 'Assigned modified';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'conclude',op[9],3,'Auto conclusion',null,null,null,null,null,null,'recommend_maintain');raise exception 'Manager self conclude';exception when insufficient_privilege then n:=n+1;end;
 foreach i in array array[1,2,4,5,6,7,8,9,11] loop
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u[i],'role','authenticated','session_id',ss[i])::text,true);perform set_config('request.jwt.claim.sub',u[i]::text,true);
  begin perform public.schoolnet_s6c_appeal_get(inc);raise exception 'Unauthorized read %',i;exception when insufficient_privilege then n:=n+1;end;
  begin perform public.schoolnet_s6c_appeal_command(inc,'conclude',op[9],3,'Unauthorized',null,null,null,null,null,null,'recommend_maintain');raise exception 'Unauthorized conclusion %',i;exception when insufficient_privilege then n:=n+1;end;
  begin perform public.schoolnet_s6c_appeal_command(inc,'register',op[6],0,'Motif de contestation TEST',2,current_date,'Source TEST','Réception TEST',ev[1]);raise exception 'Unauthorized register replay %',i;exception when insufficient_privilege then n:=n+1;end;
 end loop;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[10],'role','authenticated','session_id',ss[10])::text,true);perform set_config('request.jwt.claim.sub',u[10]::text,true);
 j:=public.schoolnet_s6c_appeal_get(inc);
 if j->>'responsible' is distinct from 'false' or j->'decision'->>'decision_reason' is distinct from 'Décision motivée TEST A' or j->'eligible_reviewers' is distinct from '[]'::jsonb
  or j::text like '%NOTE PRIVEE A%' or j::text like '%'||ev[1]::text||'%' or j->'events'->2->>'has_document_reference' is distinct from 'true' then raise exception 'Reviewer minimum scope';end if;n:=n+1;
 if public.schoolnet_s6c_appeal_get(inc,1,2)->'events'->0->>'action' is distinct from 'register' then raise exception 'Pagination';end if;n:=n+1;
 begin perform public.schoolnet_s6c_get(inc);raise exception 'Private instruction access';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6b_evidence_list(inc);raise exception 'Private file access';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_get(inc);raise exception 'Initial decision dossier access';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_get(inc3);raise exception 'Unassigned appeal';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'conclude',op[9],2,'Version ancienne',null,null,null,null,null,null,'recommend_maintain');raise exception 'Stale review';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'conclude',op[9],3,'Annulation',null,null,null,null,null,null,'annul');raise exception 'Unsupported official remedy';exception when invalid_parameter_value then n:=n+1;end;
 j:=public.schoolnet_s6c_appeal_command(inc,'return',op[9],3,'Demande de complément TEST');if j->>'state' is distinct from 'returned' then raise exception 'Return';end if;n:=n+1;
 begin perform public.schoolnet_s6c_appeal_get(inc);raise exception 'Returned still readable';exception when insufficient_privilege then n:=n+1;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 perform public.schoolnet_s6c_appeal_command(inc,'append',op[10],4,'Complément après retour',null,current_date,'Source TEST','Receipt TEST');
 perform public.schoolnet_s6c_appeal_command(inc,'assign',op[11],5,'Nouvelle désignation TEST',null,null,null,null,null,u[10]);
 perform public.schoolnet_s6b_evidence_withdraw(inc,ev[1]);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[10],'role','authenticated','session_id',ss[10])::text,true);perform set_config('request.jwt.claim.sub',u[10]::text,true);
 if public.schoolnet_s6c_appeal_get(inc)->'appeal'->>'context_current' is distinct from 'false' then raise exception 'Changed piece stale flag';end if;n:=n+1;
 begin perform public.schoolnet_s6c_appeal_command(inc,'conclude',op[12],6,'Pièce modifiée',null,null,null,null,null,null,'recommend_reconsider');raise exception 'Stale evidence conclude';exception when sqlstate 'PT409' then n:=n+1;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 perform public.schoolnet_s6c_appeal_command(inc,'recall',op[12],6,'Pièce retirée, reprendre');
 begin perform public.schoolnet_s6c_appeal_command(inc,'append',op[13],7,'Pièce retirée jointe',null,current_date,'Source TEST','Receipt TEST',ev[1]);raise exception 'Withdrawn reference';exception when sqlstate 'PT409' then n:=n+1;end;
 perform public.schoolnet_s6c_appeal_command(inc,'append',op[13],7,'Complément TEST après retrait',null,current_date,'Source TEST','Receipt TEST');
 perform public.schoolnet_s6c_appeal_command(inc,'assign',op[14],8,'Désignation finale TEST',null,null,null,null,null,u[10]);
 -- Revocation fences read/sign. No changes to initial decision.
 execute 'reset role';
 update auth.sessions set not_after=now()-interval '1 minute' where id=ss[10];
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[10],'role','authenticated','session_id',ss[10])::text,true);perform set_config('request.jwt.claim.sub',u[10]::text,true);
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_appeal_get(inc);raise exception 'Expired read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'conclude',op[15],9,'Expired',null,null,null,null,null,null,'recommend_reconsider');raise exception 'Expired conclude';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 update auth.sessions set not_after=now()+interval '1 day' where id=ss[10];
 update public.schoolnet_school_memberships set status='revoked',revoked_at=now() where school_id=sch[1] and user_id=u[10];
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_appeal_get(inc);raise exception 'Revoked affiliation read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc,'conclude',op[15],9,'Revoked',null,null,null,null,null,null,'recommend_reconsider');raise exception 'Revoked affiliation conclude';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 update public.schoolnet_school_memberships set status='active',revoked_at=null where school_id=sch[1] and user_id=u[10];
 execute 'set local role authenticated';
 j:=public.schoolnet_s6c_appeal_command(inc,'conclude',op[15],9,'Avis interne motivé TEST, réexaminer',null,null,null,null,null,null,'recommend_reconsider');
 if j->>'state' is distinct from 'reviewed' or j->>'row_version' is distinct from '10' then raise exception 'Conclude';end if;n:=n+1;
 if public.schoolnet_s6c_appeal_command(inc,'conclude',op[15],9,'Avis interne motivé TEST, réexaminer',null,null,null,null,null,null,'recommend_reconsider')->>'replayed' is distinct from 'true' then raise exception 'Conclusion replay';end if;n:=n+1;
 begin perform public.schoolnet_s6c_appeal_command(inc,'conclude',op[16],10,'Autre avis',null,null,null,null,null,null,'recommend_maintain');raise exception 'Conclusion replaced';exception when sqlstate 'PT409' then n:=n+1;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 j:=public.schoolnet_s6c_appeal_get(inc);
 if j->'appeal'->>'review_outcome' is distinct from 'recommend_reconsider' or j->'decision'->>'state' is distinct from 'accepted' or jsonb_array_length(j->'events')<>10 then raise exception 'Separate result';end if;n:=n+1;
 if j->'events'->9->>'evidence_state' is distinct from 'withdrawn' then raise exception 'Historical document state';end if;n:=n+1;
 begin perform public.schoolnet_s6c_appeal_command(inc,'append',op[16],10,'Autre recours',null,current_date,'Source TEST','Receipt TEST');raise exception 'Reviewed edited';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'reject',op[16],2,'Change decision');raise exception 'Initial decision changed';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_command(inc,'resume',op[16],3,null,null,null,null,null,null,'Change instruction');raise exception 'Initial instruction reopened';exception when sqlstate 'PT409' then n:=n+1;end;
 -- Other neutral outcome is also recorded as an opinion, no replacement of decision.
 perform public.schoolnet_s6c_appeal_command(inc6,'register',op[26],0,'Contestation TEST maintien',2,current_date,'Source TEST','Receipt TEST');
 perform public.schoolnet_s6c_appeal_command(inc6,'assign',op[27],1,'Désigner B',null,null,null,null,null,u[10]);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[10],'role','authenticated','session_id',ss[10])::text,true);perform set_config('request.jwt.claim.sub',u[10]::text,true);
 j:=public.schoolnet_s6c_appeal_command(inc6,'conclude',op[28],2,'Avis interne motivé TEST, maintien',null,null,null,null,null,null,'recommend_maintain');
 if j->>'state' is distinct from 'reviewed' or public.schoolnet_s6c_appeal_get(inc6)->'appeal'->>'review_outcome' is distinct from 'recommend_maintain' then raise exception 'Maintain opinion';end if;n:=n+1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 -- Case on a rejected measure; review mandate revocation then regulation revocation.
 perform public.schoolnet_s6c_appeal_command(inc3,'register',op[17],0,'Contestation TEST refus',2,current_date,'Source TEST','Receipt TEST');
 execute 'reset role';
 perform schoolnet_private.s6c_review_control(pol[1],'TEST_MEASURE',u[11],'grant','TEST mandat C');
 execute 'set local role authenticated';
 perform public.schoolnet_s6c_appeal_command(inc3,'assign',op[18],1,'Désigner C',null,null,null,null,null,u[11]);
 execute 'reset role';
 perform schoolnet_private.s6c_review_control(pol[1],'TEST_MEASURE',u[11],'revoke','TEST retrait C');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[11],'role','authenticated','session_id',ss[11])::text,true);perform set_config('request.jwt.claim.sub',u[11]::text,true);
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_appeal_get(inc3);raise exception 'Revoked review read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc3,'conclude',op[19],2,'Révoqué',null,null,null,null,null,null,'recommend_maintain');raise exception 'Revoked review conclude';exception when insufficient_privilege then n:=n+1;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 if public.schoolnet_s6c_appeal_get(inc3)->'appeal'->>'mandate_active' is distinct from 'false' then raise exception 'Revocation flag';end if;n:=n+1;
 perform public.schoolnet_s6c_appeal_command(inc3,'recall',op[19],2,'Mandat retiré');
 perform public.schoolnet_s6c_appeal_command(inc3,'assign',op[20],3,'Désigner B',null,null,null,null,null,u[10]);
 execute 'reset role';
 perform schoolnet_private.s6c_catalog_control(pol[1],'revoke','TEST règlement retiré');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[10],'role','authenticated','session_id',ss[10])::text,true);perform set_config('request.jwt.claim.sub',u[10]::text,true);
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_appeal_get(inc3);raise exception 'Revoked policy read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc3,'conclude',op[21],4,'Règlement retiré',null,null,null,null,null,null,'recommend_maintain');raise exception 'Revoked policy conclude';exception when insufficient_privilege then n:=n+1;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 j:=public.schoolnet_s6c_appeal_command(inc5,'register',op[22],0,'Réception malgré règlement retiré',2,current_date,'Source TEST','Receipt TEST');
 if j->>'state' is distinct from 'received' or public.schoolnet_s6c_appeal_get(inc5)->'eligible_reviewers' is distinct from '[]'::jsonb then raise exception 'Receipt blocked by policy';end if;n:=n+1;
 begin perform public.schoolnet_s6c_appeal_command(inc5,'assign',op[23],1,'Mandat obsolète',null,null,null,null,null,u[10]);raise exception 'Old policy assigned';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 update public.schoolnet_school_student_class_assignments set status='revoked',revoked_at=now() where id=sa[1];
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_appeal_get(inc);raise exception 'Transferred read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_appeal_command(inc5,'append',op[23],1,'Transféré',null,current_date,'Source TEST','Receipt TEST');raise exception 'Transferred write';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 if (select md5(to_jsonb(t)::text) from schoolnet_private.s6b_incidents t where id=inc) is distinct from fact_hash then raise exception '6B original changed';end if;n:=n+1;
 if (select md5(to_jsonb(t)::text) from schoolnet_private.s6c_instructions t where incident_id=inc) is distinct from original_hash then raise exception '6C1 original changed';end if;n:=n+1;
 if (select md5(string_agg(to_jsonb(t)::text,'|' order by t.incident_id)) from schoolnet_private.s6c_decisions t where t.incident_id in (inc,inc2,inc3,inc4,inc5,inc6)) is distinct from decision_hash then raise exception '6C2 initial decisions changed';end if;n:=n+1;
 if (select md5(string_agg(to_jsonb(t)::text,'|' order by t.incident_id,t.row_version)) from schoolnet_private.s6c_decision_events t where t.incident_id in (inc,inc2,inc3,inc4,inc5,inc6)) is distinct from decision_event_hash then raise exception '6C2 initial journal changed';end if;n:=n+1;
 if (select count(*) from schoolnet_private.s6c_appeal_events where incident_id=inc)<>10 or (select snapshot->>'review_ref' from schoolnet_private.s6c_appeal_events where incident_id=inc and row_version=10) is distinct from 'TEST mandat B' then raise exception 'Appeal journal';end if;n:=n+1;
 insert into s6c3_qa_result values('6.C.3 SQL sandbox — rollback only',n);
end $qa$;
select * from s6c3_qa_result;
