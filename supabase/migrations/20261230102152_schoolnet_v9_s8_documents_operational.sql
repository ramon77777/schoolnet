-- Authorized operational production deployment. One transaction, no R2.5 or enrollment write.
begin;
set local lock_timeout='5s';
set local statement_timeout='120s';
do $pre$
begin
 if to_regclass('public.student_enrollments') is null or to_regclass('schoolnet_private.s8_scopes') is not null or to_regnamespace('schoolnet_s8_rpc') is not null or to_regprocedure('schoolnet_private.s7d_pdf_text(integer,integer,integer,boolean,text,text)') is null or to_regprocedure('schoolnet_private.s7a_allowed(uuid)') is null then raise exception 'Preflight mismatch';end if;
 if (select count(*) from public.student_enrollments)<>3 or (select count(*) from public.student_enrollment_events)<>5 then raise exception 'Enrollment inventory changed';end if;
 if (select md5(coalesce(string_agg(to_jsonb(e)::text,'' order by id),'')) from public.student_enrollments e)<>'2dfbaba043417c502df58ac232eabb37' or (select md5(coalesce(string_agg(to_jsonb(e)::text,'' order by id),'')) from public.student_enrollment_events e)<>'17f7d92ec04d23c0b5f2a01ca035b44a' then raise exception 'Enrollment fingerprints changed; stop';end if;
end $pre$;
-- SCHOOLNET 8.A-F. Candidate only. No seed, no release, no update to inscriptions or R2.5.
-- Reuses S7.D's private renderer primitives and SHA-256 archive. Only approved scopes can issue.
-- Isolated internal RPC namespace: no USAGE grant on the pre-existing private schema.
create schema schoolnet_s8_rpc;
revoke all on schema schoolnet_s8_rpc from public,anon,authenticated,service_role;
grant usage on schema schoolnet_s8_rpc to authenticated,anon;
create table schoolnet_private.s8_scopes(
 school_id uuid not null references public.schoolnet_schools(id) on delete restrict,
 school_year_id uuid not null references public.school_years(id) on delete restrict,
 mode text not null check(mode in('TEST','REAL')), enabled boolean not null default false,
 primary key(school_id,school_year_id,mode)
);
create unique index s8_one_enabled_mode on schoolnet_private.s8_scopes(school_id,school_year_id) where enabled;
create table schoolnet_private.s8_templates(
 id uuid primary key default gen_random_uuid(),school_id uuid not null,school_year_id uuid not null,mode text not null,
 version integer not null check(version>0),signer_title text not null check(char_length(signer_title) between 3 and 100),
 approval_reference text not null check(char_length(approval_reference) between 3 and 200),created_by uuid not null,created_at timestamptz not null default now(),
 foreign key(school_id,school_year_id,mode) references schoolnet_private.s8_scopes(school_id,school_year_id,mode),
 unique(school_id,school_year_id,mode,version)
);
create table schoolnet_private.s8_requests(
 id uuid primary key,school_id uuid not null,school_year_id uuid not null,mode text not null,
 enrollment_id uuid not null,student_id uuid not null,template_id uuid not null references schoolnet_private.s8_templates(id) on delete restrict,
 requested_by uuid not null,requested_at timestamptz not null default now(),
 state text not null default 'submitted' check(state in('submitted','issued','rejected','revoked')),
 reviewed_by uuid,reviewed_at timestamptz,decision_reason text,
 foreign key(school_id,school_year_id,mode) references schoolnet_private.s8_scopes(school_id,school_year_id,mode)
);
create unique index s8_one_current_request on schoolnet_private.s8_requests(enrollment_id,mode) where state in('submitted','issued');
create index s8_requests_school on schoolnet_private.s8_requests(school_id,requested_at desc);
create index s8_requests_student on schoolnet_private.s8_requests(student_id,requested_at desc);
create sequence schoolnet_private.s8_test_seq as bigint maxvalue 9999999999 no cycle;
create sequence schoolnet_private.s8_real_seq as bigint maxvalue 9999999999 no cycle;
create table schoolnet_private.s8_documents(
 request_id uuid primary key references schoolnet_private.s8_requests(id) on delete restrict, number text not null unique,
 snapshot jsonb not null check(jsonb_typeof(snapshot)='object'),
 pdf_bytes bytea not null check(octet_length(pdf_bytes) between 500 and 131072),
 sha256 text not null check(sha256 ~ '^[0-9a-f]{64}$' and sha256=encode(extensions.digest(pdf_bytes,'sha256'),'hex')),
 token_hash bytea not null unique check(octet_length(token_hash)=32),
 issued_at timestamptz not null,issued_by uuid not null
);
create table schoolnet_private.s8_events(
 id bigint generated always as identity primary key,request_id uuid not null references schoolnet_private.s8_requests(id) on delete restrict,
 action text not null check(action in('request','issue','reject','revoke','download')),
 actor_id uuid not null,occurred_at timestamptz not null default clock_timestamp()
);
create index s8_events_request on schoolnet_private.s8_events(request_id,occurred_at);
do $$declare r text;begin foreach r in array array['s8_scopes','s8_templates','s8_requests','s8_documents','s8_events'] loop
 execute format('alter table schoolnet_private.%I enable row level security',r);
 execute format('revoke all on schoolnet_private.%I from public,anon,authenticated,service_role',r);
end loop;end$$;
revoke all on sequence schoolnet_private.s8_test_seq,schoolnet_private.s8_real_seq,schoolnet_private.s8_events_id_seq from public,anon,authenticated,service_role;

create function schoolnet_private.s8_role() returns text language sql stable security definer set search_path=pg_catalog as $$
 select p.role::text from public.profiles p join auth.users u on u.id=p.id
 where p.id=auth.uid() and p.role::text in('school_admin','parent','student')
 and u.deleted_at is null and (u.banned_until is null or u.banned_until<=now()) and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 and exists(select 1 from auth.sessions ss where ss.user_id=p.id and ss.id::text=auth.jwt()->>'session_id' and (ss.not_after is null or ss.not_after>now()))
$$;
create function schoolnet_private.s8_can_read(p_school uuid,p_student uuid) returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select coalesce(case schoolnet_private.s8_role()
 when 'school_admin' then schoolnet_private.s7a_allowed(p_school)
 when 'student' then p_student=auth.uid()
 when 'parent' then exists(select 1 from public.parent_links where parent_id=auth.uid() and student_id=p_student)
 else false end,false)
 and exists(select 1 from public.schoolnet_schools where id=p_school and status='active')
$$;
-- Official enrollment is the source of truth, never written by this module.
create function schoolnet_private.s8_source(p_enrollment uuid) returns jsonb language sql stable security definer set search_path=pg_catalog as $$
 select jsonb_build_object('enrollment_id',e.id,'enrollment_number',e.enrollment_number,'student_id',e.student_id,'student_name',p.full_name,
 'school_id',s.id,'school_name',s.name,'school_code',s.code,'school_year_id',y.id,'school_year',y.name,'class_name',c.name,'enrolled_on',e.enrolled_on)
 from public.student_enrollments e join public.classes c on c.id=e.class_id and c.school_year_id=e.school_year_id and c.learning_context='school'
 join public.schoolnet_schools s on s.id=c.school_id and s.status='active' join public.school_years y on y.id=e.school_year_id and y.is_current
 join public.profiles p on p.id=e.student_id and p.role::text='student'
 where e.id=p_enrollment and e.status::text='active' and schoolnet_private.s8_can_read(s.id,p.id)
 and exists(select 1 from schoolnet_private.s8_scopes g where g.school_id=s.id and g.school_year_id=y.id and g.enabled)
$$;
create function schoolnet_private.s8_require_scope(p_school uuid,p_year uuid,p_mode text) returns void language plpgsql security definer set search_path=pg_catalog as $$
begin
 perform 1 from schoolnet_private.s8_scopes where school_id=p_school and school_year_id=p_year and mode=p_mode and enabled for share;
 if not found then raise exception 'Périmètre documentaire fermé' using errcode='42501';end if;
end$$;
create function schoolnet_private.s8_request_meta(p_id uuid) returns jsonb language sql stable security definer set search_path=pg_catalog as $$
 select jsonb_build_object('id',r.id,'school_id',r.school_id,'school_name',s.name,'school_year_id',r.school_year_id,'year_name',y.name,
 'student_name',p.full_name,'state',r.state,'mode',r.mode,'template_version',t.version,'requested_at',r.requested_at,'decision_reason',r.decision_reason,
 'number',d.number,'sha256',d.sha256,'size_bytes',octet_length(d.pdf_bytes))
 from schoolnet_private.s8_requests r join schoolnet_private.s8_templates t on t.id=r.template_id join public.schoolnet_schools s on s.id=r.school_id
 join public.school_years y on y.id=r.school_year_id join public.profiles p on p.id=r.student_id
 left join schoolnet_private.s8_documents d on d.request_id=r.id
 where r.id=p_id and schoolnet_private.s8_can_read(r.school_id,r.student_id)
$$;
create function schoolnet_s8_rpc.schoolnet_s8_context(p_offset integer default 0) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare rr text:=schoolnet_private.s8_role();
begin
 if rr is null then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_offset is null or p_offset not between 0 and 100000 then raise exception 'Pagination invalide' using errcode='22023';end if;
 return jsonb_build_object('role',rr,'scopes',coalesce((
 select jsonb_agg(x order by x->>'school_name',x->>'year_name') from (
 select jsonb_build_object('school_id',g.school_id,'school_name',s.name,'year_id',g.school_year_id,'year_name',y.name,'mode',g.mode,
 'version',t.version,'signer_title',t.signer_title) x
 from schoolnet_private.s8_scopes g join public.schoolnet_schools s on s.id=g.school_id join public.school_years y on y.id=g.school_year_id and y.is_current
 left join lateral (select version,signer_title from schoolnet_private.s8_templates where school_id=g.school_id and school_year_id=g.school_year_id and mode=g.mode order by version desc limit 1)t on true
 where g.enabled and rr='school_admin' and schoolnet_private.s7a_allowed(g.school_id))a),'[]'::jsonb),
 'enrollments',coalesce((select jsonb_agg(x order by x->>'student_name',x->>'enrollment_id') from (
 select schoolnet_private.s8_source(e.id)||jsonb_build_object('mode',g.mode,'template_ready',exists(select 1 from schoolnet_private.s8_templates t where (t.school_id,t.school_year_id,t.mode)=(g.school_id,g.school_year_id,g.mode))) x
 from public.student_enrollments e join public.classes c on c.id=e.class_id join schoolnet_private.s8_scopes g on g.school_id=c.school_id and g.school_year_id=e.school_year_id and g.enabled
 where schoolnet_private.s8_source(e.id) is not null order by e.id limit 101 offset p_offset)a),'[]'::jsonb));
end$$;
create function schoolnet_s8_rpc.schoolnet_s8_template(p_school uuid,p_year uuid,p_mode text,p_expected integer,p_title text,p_reference text) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare v integer; t schoolnet_private.s8_templates%rowtype;
begin
 if not schoolnet_private.s7a_allowed(p_school) then raise exception 'Accès refusé' using errcode='42501';end if;
 perform schoolnet_private.s8_require_scope(p_school,p_year,p_mode);
 perform 1 from public.schoolnet_school_memberships m join auth.sessions ss on ss.user_id=m.user_id and ss.id::text=auth.jwt()->>'session_id'
 where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null for share of m,ss;
 if not found or not schoolnet_private.s7a_allowed(p_school) then raise exception 'Accès refusé' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school::text||p_year::text||p_mode,8001));
 select coalesce(max(version),0) into v from schoolnet_private.s8_templates where school_id=p_school and school_year_id=p_year and mode=p_mode;
 if p_expected is distinct from v then raise exception 'Version modifiée' using errcode='PT409';end if;
 if p_title is null or char_length(btrim(p_title)) not between 3 and 100 or p_reference is null or char_length(btrim(p_reference)) not between 3 and 200 or p_title ~ '[[:cntrl:]]' or p_reference ~ '[[:cntrl:]]' then raise exception 'Fonction du signataire et référence obligatoires' using errcode='22023';end if;
 -- Same WinAnsi contract as existing receipt; unsupported characters fail before a template is accepted.
 perform schoolnet_private.s7d_pdf_text(42,42,10,false,'0.08 0.15 0.28',btrim(p_title));
 insert into schoolnet_private.s8_templates(school_id,school_year_id,mode,version,signer_title,approval_reference,created_by)
 values(p_school,p_year,p_mode,v+1,btrim(p_title),btrim(p_reference),auth.uid()) returning * into t;
 return jsonb_build_object('id',t.id,'version',t.version);
end$$;
create function schoolnet_s8_rpc.schoolnet_s8_list(p_school uuid default null,p_offset integer default 0) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
begin
 if schoolnet_private.s8_role() is null or (p_school is not null and schoolnet_private.s8_role()='school_admin' and not schoolnet_private.s7a_allowed(p_school)) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_offset is null or p_offset not between 0 and 100000 then raise exception 'Pagination invalide' using errcode='22023';end if;
 return jsonb_build_object('rows',coalesce((select jsonb_agg(schoolnet_private.s8_request_meta(id) order by requested_at desc,id) from (
 select id,requested_at from schoolnet_private.s8_requests r where (p_school is null or r.school_id=p_school) and schoolnet_private.s8_can_read(r.school_id,r.student_id)
 order by requested_at desc,id limit 51 offset p_offset)x),'[]'::jsonb));
end$$;
create function schoolnet_s8_rpc.schoolnet_s8_request(p_id uuid,p_enrollment uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare src jsonb; scope schoolnet_private.s8_scopes%rowtype;t uuid;r schoolnet_private.s8_requests%rowtype;
begin
 if p_id is null or p_enrollment is null then raise exception 'Dossier requis' using errcode='22023';end if;
 src:=schoolnet_private.s8_source(p_enrollment);
 if src is null then raise exception 'Inscription non habilitée' using errcode='42501';end if;
 select * into scope from schoolnet_private.s8_scopes where school_id=(src->>'school_id')::uuid and school_year_id=(src->>'school_year_id')::uuid and enabled for share;
 if not found then raise exception 'Périmètre fermé' using errcode='42501';end if;
 -- Lock the revocable identity, source and relationship before writing a request.
 perform 1 from auth.sessions ss join auth.users u on u.id=ss.user_id join public.profiles p on p.id=u.id
 where ss.user_id=auth.uid() and ss.id::text=auth.jwt()->>'session_id' for share of ss,u,p;
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 perform 1 from public.student_enrollments e join public.classes c on c.id=e.class_id join public.school_years y on y.id=e.school_year_id
 where e.id=p_enrollment for share of e,c,y;
 if schoolnet_private.s8_role()='parent' then
 perform 1 from public.parent_links where parent_id=auth.uid() and student_id=(src->>'student_id')::uuid for share;
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 elsif schoolnet_private.s8_role()='school_admin' then
 perform 1 from public.schoolnet_school_memberships where school_id=scope.school_id and user_id=auth.uid() and member_role='school_admin' and status='active' and revoked_at is null for share;
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 end if;
 src:=schoolnet_private.s8_source(p_enrollment);
 if src is null or src->>'school_id'<>scope.school_id::text or src->>'school_year_id'<>scope.school_year_id::text then raise exception 'Inscription non habilitée' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_enrollment::text||scope.mode,8002));
 select * into r from schoolnet_private.s8_requests where id=p_id;
 if found then
 if r.enrollment_id<>p_enrollment or r.requested_by<>auth.uid() or r.mode<>scope.mode then raise exception 'Conflit de demande' using errcode='PT409';end if;
 return schoolnet_private.s8_request_meta(r.id);end if;
 select * into r from schoolnet_private.s8_requests where enrollment_id=p_enrollment and mode=scope.mode and state in('submitted','issued');
 if found then return schoolnet_private.s8_request_meta(r.id);end if;
 select id into t from schoolnet_private.s8_templates where (school_id,school_year_id,mode)=(scope.school_id,scope.school_year_id,scope.mode) order by version desc limit 1;
 if not found then raise exception 'Modèle non validé' using errcode='PT409';end if;
 insert into schoolnet_private.s8_requests(id,school_id,school_year_id,mode,enrollment_id,student_id,template_id,requested_by)
 values(p_id,scope.school_id,scope.school_year_id,scope.mode,p_enrollment,(src->>'student_id')::uuid,t,auth.uid());
 insert into schoolnet_private.s8_events(request_id,action,actor_id) values(p_id,'request',auth.uid());
 insert into public.notifications(user_id,title,body,type,is_read,action_url,event_key,related_id)
 select distinct m.user_id,'Demande de document scolaire','Une demande d’attestation attend votre traitement.','info'::public.notification_type,false,'/app/school/documents','s8:request:'||p_id::text,p_id
 from public.schoolnet_school_memberships m join public.profiles p on p.id=m.user_id and p.role::text='school_admin'
 where m.school_id=scope.school_id and m.member_role='school_admin' and m.status='active' and m.revoked_at is null and m.user_id<>auth.uid();
 return schoolnet_private.s8_request_meta(p_id);
end$$;
-- Rendering: server-side, no writable storage URL; existing S7.D PDF text and wrapping helpers.
create function schoolnet_private.s8_render(p_number text,p_token text,p_snapshot jsonb) returns bytea language plpgsql immutable set search_path=pg_catalog as $$
declare lines text[];l text;ops text;doc text:=E'%PDF-1.4\n%SCHOOLNET\n';objects text[];offsets int[]:='{}';i int;xref int;y int:=659;navy text:='0.08 0.15 0.28';blue text:='0.14 0.33 0.65';white text:='1 1 1';
begin
 if p_number !~ '^ATT-(TEST|SCOL)-[0-9]{10}$' or p_token !~ '^[0-9a-f]{64}$' then raise exception 'Référence invalide' using errcode='22023';end if;
 lines:=schoolnet_private.s7d_wrap('Établissement : '||(p_snapshot->>'school_name')||' ('||(p_snapshot->>'school_code')||')',54)
 ||schoolnet_private.s7d_wrap('Année scolaire : '||(p_snapshot->>'school_year'),54)
 ||array['','Le responsable de l''établissement atteste l''inscription suivante :','']
 ||schoolnet_private.s7d_wrap('Élève : '||(p_snapshot->>'student_name'),54)
 ||schoolnet_private.s7d_wrap('Inscription : '||(p_snapshot->>'enrollment_number'),54)
 ||schoolnet_private.s7d_wrap('Classe : '||(p_snapshot->>'class_name'),54)
 ||schoolnet_private.s7d_wrap('Inscrit(e) le : '||(p_snapshot->>'enrolled_on'),54)
 ||array['','Attestation établie le '||(p_snapshot->>'issued_on')||' (UTC).']
 ||schoolnet_private.s7d_wrap('Responsable : '||(p_snapshot->>'issuer_name'),54)
 ||schoolnet_private.s7d_wrap('Fonction : '||(p_snapshot->>'signer_title'),54);
 if cardinality(lines)>23 then raise exception 'Libellés trop longs pour le modèle' using errcode='22023';end if;
 ops:=E'0.08 0.15 0.28 rg 0 750 595 92 re f\n'||schoolnet_private.s7d_pdf_text(42,810,13,true,white,'SCHOOLNET')||schoolnet_private.s7d_pdf_text(42,779,21,true,white,'Attestation de scolarité')||schoolnet_private.s7d_pdf_text(42,757,11,true,white,p_number);
 ops:=ops||E'0.96 0.93 0.86 rg 42 711 511 25 re f\n'||schoolnet_private.s7d_pdf_text(53,720,11,true,'0.45 0.25 0.06',case when p_snapshot->>'mode'='TEST' then 'SPÉCIMEN TEST - SANS VALEUR OFFICIELLE' else 'VALIDATION INTERNE - SIGNATURE ET CACHET REQUIS' end);
 foreach l in array lines loop if l<>'' then ops:=ops||schoolnet_private.s7d_pdf_text(50,y,12,false,navy,l);end if;y:=y-17;end loop;
 ops:=ops||schoolnet_private.s7d_pdf_text(50,237,11,true,blue,'Signature et cachet du responsable :');
 ops:=ops||E'0.82 0.87 0.93 RG 0.7 w 42 145 m 553 145 l S\n';
 ops:=ops||schoolnet_private.s7d_pdf_text(42,125,11,true,blue,'Vérifier l''état du document sur SCHOOLNET')||schoolnet_private.s7d_pdf_text(42,109,9,false,navy,'https://schoolnet-snowy.vercel.app/verifier-document')||schoolnet_private.s7d_pdf_text(42,91,9,false,navy,p_token)||schoolnet_private.s7d_pdf_text(42,72,8,false,navy,'Le jeton vérifie le statut du registre, pas la signature manuscrite.')||schoolnet_private.s7d_pdf_text(42,50,8,false,navy,'Document figé, conservé dans un registre privé. Ne pas diffuser le jeton.');
 objects:=array['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Count 1 /Kids [5 0 R] >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>','<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /FR 3 0 R /FB 4 0 R >> >> /Contents 6 0 R >>','<< /Length '||octet_length(ops)||' >>'||E'\nstream\n'||ops||'endstream'];
 for i in 1..cardinality(objects) loop offsets:=array_append(offsets,octet_length(doc));doc:=doc||i||E' 0 obj\n'||objects[i]||E'\nendobj\n';end loop;
 xref:=octet_length(doc);doc:=doc||E'xref\n0 '||(cardinality(objects)+1)||E'\n0000000000 65535 f \n';
 for i in 1..cardinality(offsets) loop doc:=doc||lpad(offsets[i]::text,10,'0')||E' 00000 n \n';end loop;
 doc:=doc||E'trailer\n<< /Size '||(cardinality(objects)+1)||E' /Root 1 0 R >>\nstartxref\n'||xref||E'\n%%EOF\n';
 return convert_to(doc,'UTF8');
end$$;
create function schoolnet_s8_rpc.schoolnet_s8_review(p_id uuid,p_action text,p_confirmed boolean,p_reason text default null) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare r schoolnet_private.s8_requests%rowtype;t schoolnet_private.s8_templates%rowtype;src jsonb; snap jsonb;token text;num text;pdf bytea;ts timestamptz:=clock_timestamp();issuer text;target text;requester_role text;
begin
 select * into r from schoolnet_private.s8_requests where id=p_id;
 if not found or not schoolnet_private.s7a_allowed(r.school_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 perform schoolnet_private.s8_require_scope(r.school_id,r.school_year_id,r.mode);
 -- Lock current membership and session before sensitive decisions.
 perform 1 from public.schoolnet_school_memberships m join auth.sessions ss on ss.user_id=m.user_id and ss.id::text=auth.jwt()->>'session_id'
 where m.school_id=r.school_id and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null for share of m,ss;
 if not found or not schoolnet_private.s7a_allowed(r.school_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 select * into r from schoolnet_private.s8_requests where id=p_id for update;
 if p_confirmed is distinct from true or p_action is null or p_action not in('issue','reject','revoke') then raise exception 'Confirmation requise' using errcode='22023';end if;
 target:=case p_action when 'issue' then 'issued' when 'reject' then 'rejected' else 'revoked' end;
 if r.state=target then return schoolnet_private.s8_request_meta(p_id);end if;
 if (p_action='revoke' and r.state<>'issued') or (p_action in('issue','reject') and r.state<>'submitted') then raise exception 'Transition non autorisée' using errcode='PT409';end if;
 if p_action<>'issue' and (p_reason is null or char_length(btrim(p_reason)) not between 5 and 300 or p_reason ~ '[[:cntrl:]]') then raise exception 'Motif requis' using errcode='22023';end if;
 if p_action='issue' then
  perform 1 from public.student_enrollments e join public.classes c on c.id=e.class_id join public.school_years y on y.id=e.school_year_id
  where e.id=r.enrollment_id for share of e,c,y;
  src:=schoolnet_private.s8_source(r.enrollment_id);
  if src is null or src->>'school_id'<>r.school_id::text or src->>'school_year_id'<>r.school_year_id::text or src->>'student_id'<>r.student_id::text then raise exception 'Inscription à revalider' using errcode='PT409';end if;
  select * into strict t from schoolnet_private.s8_templates where id=r.template_id and (school_id,school_year_id,mode)=(r.school_id,r.school_year_id,r.mode);
  select full_name into issuer from public.profiles where id=auth.uid();
  snap:=src||jsonb_build_object('signer_title',t.signer_title,'template_version',t.version,'issuer_name',issuer,'mode',r.mode,'issued_on',to_char(ts at time zone 'UTC','DD/MM/YYYY'));
  num:=case when r.mode='TEST' then 'ATT-TEST-'||lpad(nextval('schoolnet_private.s8_test_seq')::text,10,'0') else 'ATT-SCOL-'||lpad(nextval('schoolnet_private.s8_real_seq')::text,10,'0') end;
  token:=encode(extensions.gen_random_bytes(32),'hex');pdf:=schoolnet_private.s8_render(num,token,snap);
  insert into schoolnet_private.s8_documents(request_id,number,snapshot,pdf_bytes,sha256,token_hash,issued_at,issued_by)
  values(r.id,num,snap,pdf,encode(extensions.digest(pdf,'sha256'),'hex'),extensions.digest(token,'sha256'),ts,auth.uid());
 end if;
 update schoolnet_private.s8_requests set state=target,reviewed_by=auth.uid(),reviewed_at=ts,decision_reason=case when p_action='issue' then null else btrim(p_reason) end where id=r.id;
 insert into schoolnet_private.s8_events(request_id,action,actor_id) values(r.id,p_action,auth.uid());
 select p.role::text into requester_role from public.profiles p join auth.users u on u.id=p.id where p.id=r.requested_by and u.deleted_at is null and not coalesce(u.is_anonymous,false);
 if r.requested_by<>auth.uid() and ((requester_role='student' and r.student_id=r.requested_by) or (requester_role='parent' and exists(select 1 from public.parent_links where parent_id=r.requested_by and student_id=r.student_id))) then
  insert into public.notifications(user_id,title,body,type,is_read,action_url,event_key,related_id)
  values(r.requested_by,'Document scolaire','Le statut d’une demande a changé. Consultez votre espace.','info'::public.notification_type,false,'/app/'||requester_role||'/documents','s8:'||p_action||':'||r.id,r.id);
 end if;
 return schoolnet_private.s8_request_meta(r.id);
end$$;
create function schoolnet_s8_rpc.schoolnet_s8_download(p_id uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare r schoolnet_private.s8_requests%rowtype;d schoolnet_private.s8_documents%rowtype;
begin
 select * into r from schoolnet_private.s8_requests where id=p_id for share;
 if not found or not schoolnet_private.s8_can_read(r.school_id,r.student_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 -- Recheck the revocable session and relationship under shared row locks.
 perform 1 from auth.sessions ss join auth.users u on u.id=ss.user_id join public.profiles p on p.id=u.id
 where ss.user_id=auth.uid() and ss.id::text=auth.jwt()->>'session_id' for share of ss,u,p;
 if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 if schoolnet_private.s8_role()='parent' then
  perform 1 from public.parent_links where parent_id=auth.uid() and student_id=r.student_id for share;
  if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 elsif schoolnet_private.s8_role()='school_admin' then
  perform 1 from public.schoolnet_school_memberships where school_id=r.school_id and user_id=auth.uid() and member_role='school_admin' and status='active' and revoked_at is null for share;
  if not found then raise exception 'Accès refusé' using errcode='42501';end if;
 end if;
 if not schoolnet_private.s8_can_read(r.school_id,r.student_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 if r.state<>'issued' then raise exception 'Document non disponible' using errcode='PT409';end if;
 perform schoolnet_private.s8_require_scope(r.school_id,r.school_year_id,r.mode);
 -- Audit every authorized download; payload never appears in the list endpoint.
 select * into strict d from schoolnet_private.s8_documents where request_id=r.id;
 if d.sha256<>encode(extensions.digest(d.pdf_bytes,'sha256'),'hex') then raise exception 'Intégrité non confirmée' using errcode='PT409';end if;
 insert into schoolnet_private.s8_events(request_id,action,actor_id) values(r.id,'download',auth.uid());
 return jsonb_build_object('number',d.number,'sha256',d.sha256,'size_bytes',octet_length(d.pdf_bytes),'pdf_base64',encode(d.pdf_bytes,'base64'));
end$$;
create function schoolnet_s8_rpc.schoolnet_s8_history(p_id uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare r schoolnet_private.s8_requests%rowtype;
begin
 select * into r from schoolnet_private.s8_requests where id=p_id;
 if not found or not schoolnet_private.s7a_allowed(r.school_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('action',e.action,'at',e.occurred_at,'actor',p.full_name) order by e.occurred_at desc,e.id desc)
 from (select * from schoolnet_private.s8_events where request_id=p_id order by occurred_at desc,id desc limit 100)e left join public.profiles p on p.id=e.actor_id),'[]'::jsonb);
end$$;
-- Public token: random 256-bit value; only state/mode, no personal or establishment data.
create function schoolnet_s8_rpc.schoolnet_s8_verify(p_token text) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare s text;m text;on_gate boolean;
begin
 if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return jsonb_build_object('status','unknown');end if;
 select r.state,r.mode,g.enabled into s,m,on_gate from schoolnet_private.s8_documents d join schoolnet_private.s8_requests r on r.id=d.request_id
 join schoolnet_private.s8_scopes g on (g.school_id,g.school_year_id,g.mode)=(r.school_id,r.school_year_id,r.mode)
 where d.token_hash=extensions.digest(p_token,'sha256');
 if not found then return jsonb_build_object('status','unknown');end if;
 return jsonb_build_object('status',case when s='revoked' then 'revoked' when s='issued' and on_gate then 'valid' else 'unavailable' end,'mode',m);
end$$;
create function public.schoolnet_s8_context(p_offset integer default 0) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_s8_rpc.schoolnet_s8_context(p_offset) $$;
create function public.schoolnet_s8_template(p_school uuid,p_year uuid,p_mode text,p_expected integer,p_title text,p_reference text) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_s8_rpc.schoolnet_s8_template(p_school,p_year,p_mode,p_expected,p_title,p_reference) $$;
create function public.schoolnet_s8_list(p_school uuid default null,p_offset integer default 0) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_s8_rpc.schoolnet_s8_list(p_school,p_offset) $$;
create function public.schoolnet_s8_request(p_id uuid,p_enrollment uuid) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_s8_rpc.schoolnet_s8_request(p_id,p_enrollment) $$;
create function public.schoolnet_s8_review(p_id uuid,p_action text,p_confirmed boolean,p_reason text default null) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_s8_rpc.schoolnet_s8_review(p_id,p_action,p_confirmed,p_reason) $$;
create function public.schoolnet_s8_download(p_id uuid) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_s8_rpc.schoolnet_s8_download(p_id) $$;
create function public.schoolnet_s8_history(p_id uuid) returns jsonb language sql volatile security invoker set search_path=pg_catalog as $$ select schoolnet_s8_rpc.schoolnet_s8_history(p_id) $$;
create function public.schoolnet_s8_verify(p_token text) returns jsonb language sql stable security invoker set search_path=pg_catalog as $$ select schoolnet_s8_rpc.schoolnet_s8_verify(p_token) $$;
do $$declare f record;begin
 for f in select p.oid::regprocedure sig,n.nspname,p.proname from pg_proc p join pg_namespace n on n.oid=p.pronamespace
 where (n.nspname='schoolnet_private' and left(p.proname,3)='s8_') or (n.nspname in('public','schoolnet_s8_rpc') and left(p.proname,13)='schoolnet_s8_') loop
 execute format('revoke all on function %s from public,anon,authenticated,service_role',f.sig);
 if f.nspname in('public','schoolnet_s8_rpc') then
 execute format('grant execute on function %s to authenticated',f.sig);
 if f.proname='schoolnet_s8_verify' then execute format('grant execute on function %s to anon',f.sig);end if;
 end if;
 end loop;
end$$;
-- Authorized REAL scope for existing eligible institution. Registry is read-only; no PDF or template created.
do $pilot$
declare sch uuid; yr uuid;
begin
 select s.id,y.id into strict sch,yr from public.schoolnet_schools s cross join public.school_years y
 where s.code='SCH-000001' and s.name='Collège Test Code Auto' and s.status='active' and y.is_current and y.name='2026-2027';
 if (select count(*) from public.student_enrollments e join public.classes c on c.id=e.class_id and c.school_year_id=e.school_year_id
 where c.school_id=sch and c.name='6e A' and e.school_year_id=yr and e.status::text='active')<>1 then raise exception 'Operational roster mismatch';end if;
 insert into schoolnet_private.s8_scopes(school_id,school_year_id,mode,enabled) values(sch,yr,'REAL',true);
end $pilot$;

do $post$
begin
 if (select count(*) from schoolnet_private.s8_scopes where mode='REAL' and enabled)<>1 or exists(select 1 from schoolnet_private.s8_scopes where mode='TEST' and enabled) or (select count(*) from schoolnet_private.s8_templates)<>0 or (select count(*) from schoolnet_private.s8_requests)<>0 or (select count(*) from schoolnet_private.s8_documents)<>0 then raise exception 'Unexpected S8 business rows';end if;
 if (select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and left(p.proname,13)='schoolnet_s8_' and not p.prosecdef and has_function_privilege('authenticated',p.oid,'EXECUTE') and not has_function_privilege('service_role',p.oid,'EXECUTE'))<>8 then raise exception 'Unexpected RPC structure';end if;
 if (select md5(coalesce(string_agg(to_jsonb(e)::text,'' order by id),'')) from public.student_enrollments e)<>'2dfbaba043417c502df58ac232eabb37' or (select md5(coalesce(string_agg(to_jsonb(e)::text,'' order by id),'')) from public.student_enrollment_events e)<>'17f7d92ec04d23c0b5f2a01ca035b44a' then raise exception 'Enrollment fingerprints changed; rollback';end if;
end $post$;
commit;
