-- SCHOOLNET V9: S8 authorization is independent of the finance TEST pilot.
-- Active session, active local school administrator, active school and independently enabled current documentary scope.
create function schoolnet_private.s8_school_admin_allowed(p_school uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select coalesce(schoolnet_private.s8_role()='school_admin' and exists(
  select 1 from public.schoolnet_school_memberships m
  join public.schoolnet_schools s on s.id=m.school_id and s.status='active'
  join schoolnet_private.s8_scopes g on g.school_id=m.school_id and g.enabled
  join public.school_years y on y.id=g.school_year_id and y.is_current
  where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin'
  and m.status='active' and m.revoked_at is null
 ),false)
$$;
revoke all on function schoolnet_private.s8_school_admin_allowed(uuid) from public,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION schoolnet_private.s8_can_read(p_school uuid, p_student uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
 select coalesce(case schoolnet_private.s8_role()
 when 'school_admin' then schoolnet_private.s8_school_admin_allowed(p_school)
 when 'student' then p_student=auth.uid()
 when 'parent' then exists(select 1 from public.parent_links where parent_id=auth.uid() and student_id=p_student)
 else false end,false)
 and exists(select 1 from public.schoolnet_schools where id=p_school and status='active')
$function$
;
CREATE OR REPLACE FUNCTION schoolnet_s8_rpc.schoolnet_s8_context(p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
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
 where g.enabled and rr='school_admin' and schoolnet_private.s8_school_admin_allowed(g.school_id))a),'[]'::jsonb),
 'enrollments',coalesce((select jsonb_agg(x order by x->>'student_name',x->>'enrollment_id') from (
 select schoolnet_private.s8_source(e.id)||jsonb_build_object('mode',g.mode,'template_ready',exists(select 1 from schoolnet_private.s8_templates t where (t.school_id,t.school_year_id,t.mode)=(g.school_id,g.school_year_id,g.mode))) x
 from public.student_enrollments e join public.classes c on c.id=e.class_id join schoolnet_private.s8_scopes g on g.school_id=c.school_id and g.school_year_id=e.school_year_id and g.enabled
 where schoolnet_private.s8_source(e.id) is not null order by e.id limit 101 offset p_offset)a),'[]'::jsonb));
end$function$
;
CREATE OR REPLACE FUNCTION schoolnet_s8_rpc.schoolnet_s8_history(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare r schoolnet_private.s8_requests%rowtype;
begin
 select * into r from schoolnet_private.s8_requests where id=p_id;
 if not found or not schoolnet_private.s8_school_admin_allowed(r.school_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('action',e.action,'at',e.occurred_at,'actor',p.full_name) order by e.occurred_at desc,e.id desc)
 from (select * from schoolnet_private.s8_events where request_id=p_id order by occurred_at desc,id desc limit 100)e left join public.profiles p on p.id=e.actor_id),'[]'::jsonb);
end$function$
;
CREATE OR REPLACE FUNCTION schoolnet_s8_rpc.schoolnet_s8_list(p_school uuid DEFAULT NULL::uuid, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
begin
 if schoolnet_private.s8_role() is null or (p_school is not null and schoolnet_private.s8_role()='school_admin' and not schoolnet_private.s8_school_admin_allowed(p_school)) then raise exception 'Accès refusé' using errcode='42501';end if;
 if p_offset is null or p_offset not between 0 and 100000 then raise exception 'Pagination invalide' using errcode='22023';end if;
 return jsonb_build_object('rows',coalesce((select jsonb_agg(schoolnet_private.s8_request_meta(id) order by requested_at desc,id) from (
 select id,requested_at from schoolnet_private.s8_requests r where (p_school is null or r.school_id=p_school) and schoolnet_private.s8_can_read(r.school_id,r.student_id)
 order by requested_at desc,id limit 51 offset p_offset)x),'[]'::jsonb));
end$function$
;
CREATE OR REPLACE FUNCTION schoolnet_s8_rpc.schoolnet_s8_review(p_id uuid, p_action text, p_confirmed boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare r schoolnet_private.s8_requests%rowtype;t schoolnet_private.s8_templates%rowtype;src jsonb; snap jsonb;token text;num text;pdf bytea;ts timestamptz:=clock_timestamp();issuer text;target text;requester_role text;
begin
 select * into r from schoolnet_private.s8_requests where id=p_id;
 if not found or not schoolnet_private.s8_school_admin_allowed(r.school_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 perform schoolnet_private.s8_require_scope(r.school_id,r.school_year_id,r.mode);
 -- Lock current membership and session before sensitive decisions.
 perform 1 from public.schoolnet_school_memberships m join auth.sessions ss on ss.user_id=m.user_id and ss.id::text=auth.jwt()->>'session_id'
 where m.school_id=r.school_id and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null for share of m,ss;
 if not found or not schoolnet_private.s8_school_admin_allowed(r.school_id) then raise exception 'Accès refusé' using errcode='42501';end if;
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
end$function$
;
CREATE OR REPLACE FUNCTION schoolnet_s8_rpc.schoolnet_s8_template(p_school uuid, p_year uuid, p_mode text, p_expected integer, p_title text, p_reference text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
declare v integer; t schoolnet_private.s8_templates%rowtype;
begin
 if not schoolnet_private.s8_school_admin_allowed(p_school) then raise exception 'Accès refusé' using errcode='42501';end if;
 perform schoolnet_private.s8_require_scope(p_school,p_year,p_mode);
 perform 1 from public.schoolnet_school_memberships m join auth.sessions ss on ss.user_id=m.user_id and ss.id::text=auth.jwt()->>'session_id'
 where m.school_id=p_school and m.user_id=auth.uid() and m.member_role='school_admin' and m.status='active' and m.revoked_at is null for share of m,ss;
 if not found or not schoolnet_private.s8_school_admin_allowed(p_school) then raise exception 'Accès refusé' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_school::text||p_year::text||p_mode,8001));
 select coalesce(max(version),0) into v from schoolnet_private.s8_templates where school_id=p_school and school_year_id=p_year and mode=p_mode;
 if p_expected is distinct from v then raise exception 'Version modifiée' using errcode='PT409';end if;
 if p_title is null or char_length(btrim(p_title)) not between 3 and 100 or p_reference is null or char_length(btrim(p_reference)) not between 3 and 200 or p_title ~ '[[:cntrl:]]' or p_reference ~ '[[:cntrl:]]' then raise exception 'Fonction du signataire et référence obligatoires' using errcode='22023';end if;
 -- Same WinAnsi contract as existing receipt; unsupported characters fail before a template is accepted.
 perform schoolnet_private.s7d_pdf_text(42,42,10,false,'0.08 0.15 0.28',btrim(p_title));
 insert into schoolnet_private.s8_templates(school_id,school_year_id,mode,version,signer_title,approval_reference,created_by)
 values(p_school,p_year,p_mode,v+1,btrim(p_title),btrim(p_reference),auth.uid()) returning * into t;
 return jsonb_build_object('id',t.id,'version',t.version);
end$function$
;
