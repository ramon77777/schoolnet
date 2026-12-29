-- Run only in SCHOOLNET sandbox transaction; always ROLLBACK after this script.
-- Synthetic subjects/users in the existing active-year/level/catalog, no enrollment writes.
create temporary table s6c2_qa_result(label text primary key,checks integer not null);
do $qa$
declare
 u uuid[]:=array(select ('6c200000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid from generate_series(1,11) i);
 ss uuid[]:=array(select ('6c200001-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid from generate_series(1,11) i);
 sch uuid[]:=array['6c200002-0000-4000-8000-000000000001'::uuid,'6c200002-0000-4000-8000-000000000002'::uuid];
 cl uuid[]:=array['6c200003-0000-4000-8000-000000000001'::uuid,'6c200003-0000-4000-8000-000000000002'::uuid];
 sa uuid[]:=array['6c200004-0000-4000-8000-000000000001'::uuid,'6c200004-0000-4000-8000-000000000002'::uuid];
 inc uuid:='6c200005-0000-4000-8000-000000000001';
 inc2 uuid:='6c200005-0000-4000-8000-000000000002';
 roles text[]:=array['teacher','teacher','school_admin','school_admin','student','student','parent','admin','teacher','school_admin','school_admin'];
 y public.school_years%rowtype; lvl bigint; subj uuid[]:=array['6c200006-0000-4000-8000-000000000001'::uuid,'6c200006-0000-4000-8000-000000000002'::uuid]; d date; i int; n int:=0; j jsonb; status_text text;
 op uuid[]:=array(select ('6c200007-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,60) k);
 ev uuid[]:=array(select ('6c200008-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,3) k);
 fact_hash text; original_hash text;
 inc3 uuid:='6c200005-0000-4000-8000-000000000003';
 inc4 uuid:='6c200005-0000-4000-8000-000000000004';
 pol uuid[]:=array(select ('6c200009-0000-4000-8000-'||lpad(k::text,12,'0'))::uuid from generate_series(1,6) k);
 measures jsonb:=jsonb_build_array(jsonb_build_object('code','TEST_SELF','label','Mesure de recette A','authority_label','Autorité A TEST','allow_self_decision',true),
 jsonb_build_object('code','TEST_REVIEW','label','Mesure de recette B','authority_label','Autorité B TEST','allow_self_decision',false),
 jsonb_build_object('code','TEST_NONE','label','Mesure de recette C','authority_label','Autorité C TEST','allow_self_decision',false));
 delegates jsonb; other_delegates jsonb; case_id uuid;
begin
 select * into strict y from public.school_years where is_current;
 select id into strict lvl from public.levels order by id limit 1;
 d:=greatest(y.starts_on,least(current_date,y.ends_on));
 for i in 1..11 loop
  insert into auth.users(id,email,email_confirmed_at,role,aud,created_at,updated_at) values(u[i],'s6c2-qa-'||i||'@example.invalid',now(),'authenticated','authenticated',now(),now());
  insert into public.profiles(id,role,full_name) values(u[i],roles[i]::public.user_role,'S6C2 SYNTHETIQUE '||i) on conflict(id) do update set role=excluded.role,full_name=excluded.full_name;
  insert into auth.sessions(id,user_id,created_at,updated_at,not_after) values(ss[i],u[i],now(),now(),now()+interval '1 day');
 end loop;
 insert into public.schoolnet_schools(id,code,name,status,created_by) values(sch[1],'S6C2-QA-A','S6C2 QA Ecole A','active',u[8]),(sch[2],'S6C2-QA-B','S6C2 QA Ecole B','active',u[8]);
 insert into public.academic_subjects(id,code,name,school_id,created_by) values(subj[1],'S6C2QA-A','QA matière A',sch[1],u[8]),(subj[2],'S6C2QA-B','QA matière B',sch[2],u[8]);
 insert into public.classes(id,level_id,name,school_year,school_year_id,learning_context,school_id)
 values(cl[1],lvl,'S6C2 QA Classe A',y.name,y.id,'school',sch[1]),(cl[2],lvl,'S6C2 QA Classe B',y.name,y.id,'school',sch[2]);
 insert into public.schoolnet_school_memberships(school_id,user_id,member_role,assigned_by) values
 (sch[1],u[1],'teacher',u[8]),(sch[1],u[2],'teacher',u[8]),(sch[1],u[3],'school_admin',u[8]),(sch[2],u[4],'school_admin',u[8]),(sch[1],u[5],'student',u[8]),(sch[2],u[6],'student',u[8]),(sch[2],u[9],'teacher',u[8]),(sch[1],u[10],'school_admin',u[8]),(sch[1],u[11],'school_admin',u[8]);
 insert into public.schoolnet_school_student_class_assignments(id,school_id,class_id,school_year_id,student_id,assigned_by) values
 (sa[1],sch[1],cl[1],y.id,u[5],u[8]),(sa[2],sch[2],cl[2],y.id,u[6],u[8]);
 insert into public.schoolnet_school_teacher_subject_assignments(school_id,class_id,school_year_id,teacher_id,subject_id,assigned_by) values
 (sch[1],cl[1],y.id,u[1],subj[1],u[8]),(sch[1],cl[1],y.id,u[2],subj[1],u[8]),(sch[2],cl[2],y.id,u[9],subj[2],u[8]);
 -- ACLs, only owner may configure and nobody gets direct table privileges.
 if (select count(*) from pg_class c join pg_namespace ns on ns.oid=c.relnamespace
  where ns.nspname='schoolnet_private' and c.relname in ('s6c_policy_versions','s6c_policy_measures','s6c_policy_delegations','s6c_decisions','s6c_decision_events') and c.relrowsecurity)<>5 then raise exception 'RLS';end if;n:=n+1;
 if exists(select 1 from (values('authenticated'),('anon'),('service_role')) a(r)
 cross join (values('schoolnet_private.s6c_policy_versions'),('schoolnet_private.s6c_policy_measures'),('schoolnet_private.s6c_policy_delegations'),('schoolnet_private.s6c_decisions'),('schoolnet_private.s6c_decision_events')) t(tbl)
 where has_table_privilege(a.r,t.tbl,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')) then raise exception 'ACL table';end if;n:=n+1;
 if (select count(*) from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace where ns.nspname='public' and p.proname like 'schoolnet_s6c_decision_%'
  and p.prosecdef and 'search_path=pg_catalog'=any(p.proconfig) and not has_function_privilege('anon',p.oid,'EXECUTE')
  and not has_function_privilege('service_role',p.oid,'EXECUTE') and has_function_privilege('authenticated',p.oid,'EXECUTE'))<>2 then raise exception 'RPC ACL';end if;n:=n+1;
 if exists(select 1 from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace where ns.nspname='schoolnet_private' and p.proname like 's6c_%'
  and (has_function_privilege('anon',p.oid,'EXECUTE') or has_function_privilege('service_role',p.oid,'EXECUTE') or has_function_privilege('authenticated',p.oid,'EXECUTE'))) then raise exception 'Private ACL';end if;n:=n+1;
 delegates:=jsonb_build_array(
  jsonb_build_object('measure_code','TEST_SELF','authority_id',u[3],'delegation_ref','TEST delegation A','valid_from',y.starts_on,'valid_to',y.ends_on),
  jsonb_build_object('measure_code','TEST_REVIEW','authority_id',u[10],'delegation_ref','TEST delegation B','valid_from',y.starts_on,'valid_to',y.ends_on),
  jsonb_build_object('measure_code','TEST_REVIEW','authority_id',u[11],'delegation_ref','TEST delegation C','valid_from',y.starts_on,'valid_to',y.ends_on),
  jsonb_build_object('measure_code','TEST_REVIEW','authority_id',u[3],'delegation_ref','TEST delegation D','valid_from',y.starts_on,'valid_to',y.ends_on));
 other_delegates:=jsonb_build_array(jsonb_build_object('measure_code','TEST_SELF','authority_id',u[4],'delegation_ref','TEST autre établissement','valid_from',y.starts_on,'valid_to',y.ends_on));
 begin perform schoolnet_private.s6c_catalog_draft(pol[5],sch[1],y.id,'TEST règlement',measures,other_delegates);raise exception 'Cross-tenant delegation';exception when invalid_parameter_value then n:=n+1;end;
 begin perform schoolnet_private.s6c_catalog_draft(pol[5],sch[1],y.id,'TEST règlement',measures,jsonb_build_array(jsonb_build_object('measure_code','TEST_SELF','authority_id',u[1],'delegation_ref','TEST enseignant','valid_from',y.starts_on,'valid_to',y.ends_on)));raise exception 'Teacher delegation';exception when invalid_parameter_value then n:=n+1;end;
 begin perform schoolnet_private.s6c_catalog_draft(pol[5],sch[1],y.id,'TEST règlement','[]','[]');raise exception 'Empty catalogue';exception when invalid_parameter_value then n:=n+1;end;
 begin perform schoolnet_private.s6c_catalog_draft(pol[5],sch[1],y.id,'TEST règlement',measures,jsonb_build_array(jsonb_build_object('measure_code','TEST_SELF','authority_id',u[3],'delegation_ref','TEST date','valid_from',y.starts_on-1,'valid_to',y.ends_on)));raise exception 'Outside year';exception when invalid_parameter_value then n:=n+1;end;
 -- A dated delegation can exist for a different period but cannot authorize now.
 if current_date>y.starts_on then
  delegates:=delegates||jsonb_build_array(jsonb_build_object('measure_code','TEST_SELF','authority_id',u[10],'delegation_ref','TEST expirée','valid_from',y.starts_on,'valid_to',current_date-1));
 end if;
 if current_date<y.ends_on then
  delegates:=delegates||jsonb_build_array(jsonb_build_object('measure_code','TEST_SELF','authority_id',u[11],'delegation_ref','TEST future','valid_from',current_date+1,'valid_to',y.ends_on));
 end if;
 perform schoolnet_private.s6c_catalog_draft(pol[1],sch[1],y.id,'TEST règlement A (non réel)',measures,delegates);
 perform schoolnet_private.s6c_catalog_draft(pol[2],sch[2],y.id,'TEST règlement B (non réel)',measures,other_delegates);
 perform schoolnet_private.s6c_catalog_control(pol[2],'approve','TEST validation B');
 begin perform schoolnet_private.s6c_catalog_control(pol[1],'approve',' ');raise exception 'Missing approval';exception when invalid_parameter_value then n:=n+1;end;
 -- Four incidents using real 6.B/6.C.1 commands, isolated in transaction.
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[1],'role','authenticated','session_id',ss[1])::text,true);perform set_config('request.jwt.claim.sub',u[1]::text,true);
 execute 'set local role authenticated';
 foreach case_id in array array[inc,inc3,inc4] loop
  perform public.schoolnet_s6b_command('create',case_id,null,sa[1],d,'Fait synthétique école A');
  perform public.schoolnet_s6b_command('submit',case_id,1);
 end loop;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[9],'role','authenticated','session_id',ss[9])::text,true);perform set_config('request.jwt.claim.sub',u[9]::text,true);
 perform public.schoolnet_s6b_command('create',inc2,null,sa[2],d,'Fait synthétique école B');
 perform public.schoolnet_s6b_command('submit',inc2,1);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[4],'role','authenticated','session_id',ss[4])::text,true);perform set_config('request.jwt.claim.sub',u[4]::text,true);
 perform public.schoolnet_s6b_command('take_charge',inc2,2,null,null,null,null,'low');
 perform public.schoolnet_s6c_command(inc2,'open',op[1],0);
 perform public.schoolnet_s6c_command(inc2,'add_element',op[2],1,'account','Source TEST',d,'Déclaration TEST B');
 perform public.schoolnet_s6c_command(inc2,'mark_ready',op[3],2);
 j:=public.schoolnet_s6c_decision_get(inc2);if j->>'policy_id' is distinct from pol[2]::text then raise exception 'School B catalogue';end if;n:=n+1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 foreach case_id in array array[inc,inc3,inc4] loop
  perform public.schoolnet_s6b_command('take_charge',case_id,2,null,null,null,null,'moderate');
  perform public.schoolnet_s6c_command(case_id,'open',op[1],0);
  perform public.schoolnet_s6c_command(case_id,'add_element',op[2],1,'account','Source TEST',d,'NOTE PRIVEE TEST A');
  if case_id<>inc4 then perform public.schoolnet_s6c_command(case_id,'mark_ready',op[3],2);end if;
 end loop;
 j:=public.schoolnet_s6c_decision_get(inc);
 if j->'catalogue' is distinct from '[]'::jsonb or j->>'policy_id' is not null then raise exception 'Draft catalogue leaked';end if;n:=n+1;
 begin perform public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,'Proposition TEST',pol[1],'TEST_REVIEW',u[10],3);raise exception 'Draft policy accepted';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_get(inc2);raise exception 'Cross-school read';exception when insufficient_privilege then n:=n+1;end;
 begin perform schoolnet_private.s6c_catalog_control(pol[1],'approve','Self grant');raise exception 'Local self approval';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 perform schoolnet_private.s6c_catalog_control(pol[1],'approve','TEST validation A');
 perform schoolnet_private.s6c_catalog_draft(pol[3],sch[1],y.id,'TEST nouvelle version',measures,delegates);
 begin perform schoolnet_private.s6c_catalog_control(pol[3],'approve','TEST double activation');raise exception 'Two active policies';exception when sqlstate 'PT409' then n:=n+1;end;
 select md5(to_jsonb(t)::text) into fact_hash from schoolnet_private.s6b_incidents t where id=inc;
 execute 'set local role authenticated';
 j:=public.schoolnet_s6c_decision_get(inc);if j->>'policy_id' is distinct from pol[1]::text or jsonb_array_length(j->'catalogue')<>3 then raise exception 'Catalogue A';end if;n:=n+1;
 if j::text like '%TEST règlement B%' or j::text like '%'||u[4]::text||'%' then raise exception 'School B leaked';end if;n:=n+1;
 if jsonb_array_length(j->'catalogue'->0->'delegates')<>0 then raise exception 'Unconfigured measure delegates';end if;n:=n+1;
 begin perform public.schoolnet_s6c_decision_command(inc4,'propose',op[4],0,'Proposition TEST',pol[1],'TEST_SELF',u[3],2);raise exception 'Not ready';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,'Proposition TEST',pol[2],'TEST_SELF',u[4],3);raise exception 'Other policy';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,'Proposition TEST',pol[1],'UNDEFINED',u[3],3);raise exception 'Undefined measure';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,'Proposition TEST',pol[1],'TEST_NONE',u[3],3);raise exception 'No delegation';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,'Proposition TEST',pol[1],'TEST_REVIEW',u[3],3);raise exception 'Forbidden self decision';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,'Proposition TEST',pol[1],'TEST_REVIEW',u[4],3);raise exception 'Cross-school authority';exception when insufficient_privilege then n:=n+1;end;
 if current_date>y.starts_on then
  begin perform public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,'Proposition TEST',pol[1],'TEST_SELF',u[10],3);raise exception 'Expired delegation accepted';exception when insufficient_privilege then n:=n+1;end;
 end if;
 if current_date<y.ends_on then
  begin perform public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,'Proposition TEST',pol[1],'TEST_SELF',u[11],3);raise exception 'Future delegation accepted';exception when insufficient_privilege then n:=n+1;end;
 end if;
 begin perform public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,'Proposition TEST',pol[1],'TEST_REVIEW',u[10],2);raise exception 'Stale instruction';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,E'\t\n',pol[1],'TEST_REVIEW',u[10],3);raise exception 'Missing motive';exception when invalid_parameter_value then n:=n+1;end;
 j:=public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,'Proposition TEST',pol[1],'TEST_REVIEW',u[10],3);
 if j->>'state' is distinct from 'proposed' or j->>'row_version' is distinct from '1' then raise exception 'Propose';end if;n:=n+1;
 if public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,'Proposition TEST',pol[1],'TEST_REVIEW',u[10],3)->>'replayed' is distinct from 'true' then raise exception 'Replay';end if;n:=n+1;
 begin perform public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,'Autre motif',pol[1],'TEST_REVIEW',u[10],3);raise exception 'UUID collision';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'accept',op[5],1,'Auto validation');raise exception 'Not named authority';exception when insufficient_privilege then n:=n+1;end;
 foreach i in array array[1,2,4,5,6,7,8,9,11] loop
  perform set_config('request.jwt.claims',jsonb_build_object('sub',u[i],'role','authenticated','session_id',ss[i])::text,true);perform set_config('request.jwt.claim.sub',u[i]::text,true);
  begin perform public.schoolnet_s6c_decision_get(inc);raise exception 'Unauthorized read %',i;exception when insufficient_privilege then n:=n+1;end;
  begin perform public.schoolnet_s6c_decision_command(inc,'accept',op[5],1,'Unauthorized');raise exception 'Unauthorized sign %',i;exception when insufficient_privilege then n:=n+1;end;
  begin perform public.schoolnet_s6c_decision_command(inc,'propose',op[4],0,'Proposition TEST',pol[1],'TEST_REVIEW',u[10],3);raise exception 'Unauthorized replay %',i;exception when insufficient_privilege then n:=n+1;end;
 end loop;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[10],'role','authenticated','session_id',ss[10])::text,true);perform set_config('request.jwt.claim.sub',u[10]::text,true);
 j:=public.schoolnet_s6c_decision_get(inc);
 if j->>'responsible' is distinct from 'false' or j->'decision'->>'proposal_reason' is distinct from 'Proposition TEST' or j->'events' is distinct from '[]'::jsonb or j->'catalogue' is distinct from '[]'::jsonb or j::text like '%NOTE PRIVEE TEST A%' then raise exception 'Delegate read';end if;n:=n+1;
 begin perform public.schoolnet_s6c_get(inc);raise exception 'Delegate gained instruction files/notes';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6b_evidence_list(inc);raise exception 'Delegate gained evidence';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_get(inc3);raise exception 'Nonassigned case';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'accept',op[5],0,'Stale');raise exception 'Stale decision';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'accept',op[5],1,'  ');raise exception 'Blank decision';exception when invalid_parameter_value then n:=n+1;end;
 j:=public.schoolnet_s6c_decision_command(inc,'return',op[5],1,'Complément TEST requis');if j->>'state' is distinct from 'returned' then raise exception 'Return';end if;n:=n+1;
 begin perform public.schoolnet_s6c_decision_get(inc);raise exception 'Delegate read returned';exception when insufficient_privilege then n:=n+1;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 perform public.schoolnet_s6c_command(inc,'resume',op[7],3,null,null,null,null,null,null,'Complément TEST');
 perform public.schoolnet_s6c_command(inc,'add_element',op[8],4,'fact_check','Source TEST',d,'Complément TEST');
 perform public.schoolnet_s6c_command(inc,'mark_ready',op[9],5);
 perform public.schoolnet_s6c_decision_command(inc,'propose',op[6],2,'Proposition complétée TEST',pol[1],'TEST_REVIEW',u[10],6);
 -- A subsequent instruction edit invalidates the proposition, without rewriting it.
 perform public.schoolnet_s6c_command(inc,'resume',op[10],6,null,null,null,null,null,null,'Nouvel élément TEST');
 perform public.schoolnet_s6c_command(inc,'mark_ready',op[11],7);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[10],'role','authenticated','session_id',ss[10])::text,true);perform set_config('request.jwt.claim.sub',u[10]::text,true);
 begin perform public.schoolnet_s6c_decision_command(inc,'accept',op[12],3,'Obsolète');raise exception 'Stale context';exception when sqlstate 'PT409' then n:=n+1;end;
 if public.schoolnet_s6c_decision_get(inc)->'decision'->>'context_current' is distinct from 'false' then raise exception 'Stale context flag';end if;n:=n+1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 perform public.schoolnet_s6c_decision_command(inc,'withdraw',op[12],3,'Reprendre TEST');
 perform public.schoolnet_s6c_decision_command(inc,'propose',op[13],4,'Proposition révisée TEST',pol[1],'TEST_REVIEW',u[10],8);
 -- Any new evidence metadata invalidates the proposal, even without 6.C.1 changes.
 perform public.schoolnet_s6b_evidence_reserve(inc,op[14],'TEST.pdf','application/pdf',33,repeat('a',64));
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[10],'role','authenticated','session_id',ss[10])::text,true);perform set_config('request.jwt.claim.sub',u[10]::text,true);
 begin perform public.schoolnet_s6c_decision_command(inc,'accept',op[15],5,'Pièce modifiée');raise exception 'Stale evidence';exception when sqlstate 'PT409' then n:=n+1;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 perform public.schoolnet_s6c_decision_command(inc,'withdraw',op[15],5,'Pièce ajoutée');
 begin perform public.schoolnet_s6c_decision_command(inc,'propose',op[16],6,'Dépôt non terminé TEST',pol[1],'TEST_REVIEW',u[10],8);raise exception 'Pending evidence allowed';exception when sqlstate 'PT409' then n:=n+1;end;
 execute 'reset role';
 update schoolnet_private.s6b_incident_evidence set expires_at=now()-interval '1 minute' where incident_id=inc and operation_id=op[14];
 execute 'set local role authenticated';
 perform public.schoolnet_s6c_decision_command(inc,'propose',op[16],6,'Proposition finale TEST',pol[1],'TEST_REVIEW',u[10],8);
 -- Named authority must keep a live valid session + membership.
 execute 'reset role';
 update auth.sessions set not_after=now()-interval '1 minute' where id=ss[10];
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[10],'role','authenticated','session_id',ss[10])::text,true);perform set_config('request.jwt.claim.sub',u[10]::text,true);
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_decision_get(inc);raise exception 'Expired read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'accept',op[17],7,'Expired sign');raise exception 'Expired sign';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 update auth.sessions set not_after=now()+interval '1 day' where id=ss[10];
 update public.schoolnet_school_memberships set status='revoked',revoked_at=now() where school_id=sch[1] and user_id=u[10];
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_decision_get(inc);raise exception 'Revoked membership read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'accept',op[17],7,'Revoked sign');raise exception 'Revoked sign';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 update public.schoolnet_school_memberships set status='active',revoked_at=null where school_id=sch[1] and user_id=u[10];
 update auth.users set banned_until=now()+interval '1 day' where id=u[10];
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_decision_get(inc);raise exception 'Banned read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'accept',op[17],7,'Banned sign');raise exception 'Banned sign';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 update auth.users set banned_until=null where id=u[10];
 execute 'set local role authenticated';
 j:=public.schoolnet_s6c_decision_command(inc,'accept',op[17],7,'Décision simulée motivée TEST');if j->>'state' is distinct from 'accepted' or j->>'row_version' is distinct from '8' then raise exception 'Accept';end if;n:=n+1;
 if public.schoolnet_s6c_decision_command(inc,'accept',op[17],7,'Décision simulée motivée TEST')->>'replayed' is distinct from 'true' then raise exception 'Decision replay';end if;n:=n+1;
 begin perform public.schoolnet_s6c_decision_command(inc,'reject',op[18],8,'Changer décision');raise exception 'Final decision edited';exception when sqlstate 'PT409' then n:=n+1;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 begin perform public.schoolnet_s6c_command(inc,'resume',op[19],8,null,null,null,null,null,null,'Réouverture');raise exception 'Decided instruction edited';exception when sqlstate 'PT409' then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc,'withdraw',op[18],8,'Changer décision');raise exception 'Final withdrawn';exception when sqlstate 'PT409' then n:=n+1;end;
 j:=public.schoolnet_s6c_decision_get(inc);if j->'decision'->>'decided_at' is null or jsonb_array_length(j->'events')<>8 or j->'events'->0->'snapshot'->>'approval_ref' is distinct from 'TEST validation A' or j->'events'->0->'snapshot'->>'delegation_ref' is distinct from 'TEST delegation B' then raise exception 'Audit snapshot';end if;n:=n+1;
 -- Explicitly permitted self decision only, rejection is traceable and terminal.
 perform public.schoolnet_s6c_decision_command(inc3,'propose',op[20],0,'Proposition TEST C',pol[1],'TEST_SELF',u[3],3);
 j:=public.schoolnet_s6c_decision_command(inc3,'reject',op[21],1,'Mesure non retenue TEST');
 if j->>'state' is distinct from 'rejected' then raise exception 'Rejection';end if;n:=n+1;
 -- Configure pending case then revoke one named delegation. Do not erase decisions.
 perform public.schoolnet_s6c_command(inc4,'mark_ready',op[3],2);
 perform public.schoolnet_s6c_decision_command(inc4,'propose',op[22],0,'Proposition TEST D',pol[1],'TEST_REVIEW',u[10],3);
 execute 'reset role';
 perform schoolnet_private.s6c_catalog_control(pol[1],'revoke_delegation','TEST retrait B','TEST_REVIEW',u[10]);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[10],'role','authenticated','session_id',ss[10])::text,true);perform set_config('request.jwt.claim.sub',u[10]::text,true);
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_decision_get(inc4);raise exception 'Revoked delegation read';exception when insufficient_privilege then n:=n+1;end;
 begin perform public.schoolnet_s6c_decision_command(inc4,'accept',op[23],1,'Révoqué');raise exception 'Revoked delegation sign';exception when insufficient_privilege then n:=n+1;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 if public.schoolnet_s6c_decision_get(inc4)->'decision'->>'delegation_active' is distinct from 'false' then raise exception 'Revocation flag';end if;n:=n+1;
 perform public.schoolnet_s6c_decision_command(inc4,'withdraw',op[23],1,'Retrait délégation TEST');
 perform public.schoolnet_s6c_decision_command(inc4,'propose',op[24],2,'Autre autorité TEST',pol[1],'TEST_REVIEW',u[11],3);
 execute 'reset role';
 perform schoolnet_private.s6c_catalog_control(pol[1],'revoke','TEST règlement révoqué');
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[11],'role','authenticated','session_id',ss[11])::text,true);perform set_config('request.jwt.claim.sub',u[11]::text,true);
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_decision_command(inc4,'accept',op[25],3,'Règlement révoqué');raise exception 'Revoked regulation sign';exception when insufficient_privilege then n:=n+1;end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u[3],'role','authenticated','session_id',ss[3])::text,true);perform set_config('request.jwt.claim.sub',u[3]::text,true);
 if public.schoolnet_s6c_decision_get(inc4)->'catalogue' is distinct from '[]'::jsonb then raise exception 'Revoked catalogue available';end if;n:=n+1;
 execute 'reset role';
 perform schoolnet_private.s6c_catalog_control(pol[3],'approve','TEST version révisée');
 execute 'set local role authenticated';
 if public.schoolnet_s6c_decision_get(inc4)->>'policy_id' is distinct from pol[3]::text then raise exception 'New catalogue';end if;n:=n+1;
 -- Transfer/revocation of student assignment immediately fences both parties.
 execute 'reset role';
 update public.schoolnet_school_student_class_assignments set status='revoked',revoked_at=now() where id=sa[1];
 execute 'set local role authenticated';
 begin perform public.schoolnet_s6c_decision_get(inc);raise exception 'Transferred read';exception when insufficient_privilege then n:=n+1;end;
 execute 'reset role';
 if (select md5(to_jsonb(t)::text) from schoolnet_private.s6b_incidents t where id=inc) is distinct from fact_hash then raise exception 'Incident changed';end if;n:=n+1;
 if (select state from schoolnet_private.s6c_decisions where incident_id=inc)<>'accepted' or (select count(*) from schoolnet_private.s6c_decision_events where incident_id=inc)<>8 then raise exception 'Final decision/audit overwritten';end if;n:=n+1;
 if (select row_version from schoolnet_private.s6c_instructions where incident_id=inc)<>8 then raise exception 'Decided instruction changed';end if;n:=n+1;
 if (select state from schoolnet_private.s6c_policy_versions where id=pol[1])<>'revoked' or (select state from schoolnet_private.s6c_policy_versions where id=pol[3])<>'active' then raise exception 'Version history';end if;n:=n+1;
 insert into s6c2_qa_result values('6.C.2 SQL sandbox — rollback only',n);
end $qa$;
select * from s6c2_qa_result;
