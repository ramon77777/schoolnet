-- SCHOOLNET 6.B.2 — SANDBOX ONLY. Bucket provisioned by Storage API/dashboard, not SQL.
-- No changes to existing S4-F, incident facts, R2.5 or inscriptions.
create table schoolnet_private.s6b_incident_evidence (
 id uuid primary key default gen_random_uuid(),
 incident_id uuid not null references schoolnet_private.s6b_incidents(id) on delete restrict,
 uploader_id uuid not null references public.profiles(id) on delete restrict,
 operation_id uuid not null,
 label text not null check(char_length(label) between 1 and 120 and label=btrim(label) and label !~ '[[:cntrl:]/]' and strpos(label,chr(92))=0),
 mime text not null check(mime in ('application/pdf','image/jpeg','image/png')),
 byte_size integer not null check(byte_size between 1 and 5242880),
 sha256 text not null check(sha256 ~ '^[0-9a-f]{64}$'),
 object_path text generated always as ('evidence/'||id::text) stored unique,
 state text not null default 'reserved' check(state in ('reserved','ready','withdrawn')),
 created_at timestamptz not null default now(),
 expires_at timestamptz not null default (now()+interval '10 minutes'),
 ready_at timestamptz,
 withdrawn_at timestamptz,
 withdrawn_by uuid references public.profiles(id) on delete restrict,
 unique(incident_id,uploader_id,operation_id),
 check((state='reserved' and ready_at is null and withdrawn_at is null and withdrawn_by is null)
 or (state='ready' and ready_at is not null and withdrawn_at is null and withdrawn_by is null)
 or (state='withdrawn' and ready_at is not null and withdrawn_at is not null and withdrawn_by is not null))
);
create table schoolnet_private.s6b_evidence_events (
 evidence_id uuid not null references schoolnet_private.s6b_incident_evidence(id) on delete restrict,
 action text not null check(action in ('reserved','ready','withdrawn')),
 actor_id uuid not null references public.profiles(id) on delete restrict,
 occurred_at timestamptz not null default now(),
 primary key(evidence_id,action)
);
alter table schoolnet_private.s6b_incident_evidence enable row level security;
alter table schoolnet_private.s6b_evidence_events enable row level security;
revoke all on schoolnet_private.s6b_incident_evidence,schoolnet_private.s6b_evidence_events from public,anon,authenticated,service_role;
create index s6b_evidence_incident_idx on schoolnet_private.s6b_incident_evidence(incident_id,state,created_at);
-- Defence in depth: existing/future permissive policies cannot grant direct access.
create policy s6b_evidence_no_direct_access on storage.objects as restrictive for all to anon,authenticated
 using (bucket_id<>'schoolnet-incident-evidence') with check (bucket_id<>'schoolnet-incident-evidence');
create function schoolnet_private.s6b_evidence_bucket_ok()
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select exists(select 1 from storage.buckets b where id='schoolnet-incident-evidence'
 and not b.public and b.file_size_limit=5242880
 and b.allowed_mime_types @> array['application/pdf','image/jpeg','image/png']::text[]
 and b.allowed_mime_types <@ array['application/pdf','image/jpeg','image/png']::text[])
$$;
create function schoolnet_private.s6b_evidence_allowed(p_incident uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select coalesce(schoolnet_private.s6a_actor_role()='school_admin',false) and exists(
 select 1 from schoolnet_private.s6b_incidents i
 join schoolnet_private.s6b_visible_incidents(null) v on v.incident_id=i.id and v.year_current
 where i.id=p_incident and i.state='taken_in_charge' and i.responsible_id=auth.uid())
$$;
create function schoolnet_private.s6b_evidence_lock(p_incident uuid)
returns void language plpgsql security definer set search_path=pg_catalog as $$
declare i schoolnet_private.s6b_incidents%rowtype; sc schoolnet_private.s6a_observations%rowtype;
begin
 if not schoolnet_private.s6b_evidence_allowed(p_incident) then raise exception 'Accès refusé' using errcode='42501'; end if;
 select * into strict i from schoolnet_private.s6b_incidents where id=p_incident for update;
 sc:=schoolnet_private.s6a_lock_scope(i.student_assignment_id);
 if not schoolnet_private.s6b_evidence_allowed(p_incident) or
 (sc.school_id,sc.school_year_id,sc.class_id,sc.student_id) is distinct from (i.school_id,i.school_year_id,i.class_id,i.student_id)
 then raise exception 'Accès refusé' using errcode='42501'; end if;
end $$;
create function schoolnet_private.s6b_evidence_object_ok(p_path text,p_size integer,p_mime text)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select schoolnet_private.s6b_evidence_bucket_ok() and exists(select 1 from storage.objects
 where bucket_id='schoolnet-incident-evidence' and name=p_path
 and metadata->>'size'=p_size::text and metadata->>'mimetype'=p_mime)
$$;
create function public.schoolnet_s6b_evidence_reserve(p_incident_id uuid,p_operation_id uuid,p_label text,p_mime text,p_size integer,p_sha256 text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare e schoolnet_private.s6b_incident_evidence%rowtype;
begin
 perform schoolnet_private.s6b_evidence_lock(p_incident_id);
 if not schoolnet_private.s6b_evidence_bucket_ok() then raise exception 'Stockage indisponible' using errcode='PT503';end if;
 if p_operation_id is null or p_label is null or char_length(p_label) not between 1 and 120 or p_label<>btrim(p_label)
 or p_label ~ '[[:cntrl:]/]' or strpos(p_label,chr(92))>0 or p_mime is null or p_mime not in ('application/pdf','image/jpeg','image/png')
 or p_size is null or p_size not between 1 and 5242880 or p_sha256 is null or p_sha256 !~ '^[0-9a-f]{64}$'
 then raise exception 'Pièce invalide' using errcode='22023';end if;
 select * into e from schoolnet_private.s6b_incident_evidence where incident_id=p_incident_id and uploader_id=auth.uid() and operation_id=p_operation_id;
 if found then
  if (e.label,e.mime,e.byte_size,e.sha256) is distinct from (p_label,p_mime,p_size,p_sha256)
  or e.state='withdrawn' or (e.state='reserved' and e.expires_at<=clock_timestamp())
  then raise exception 'Opération expirée ou incompatible' using errcode='PT409';end if;
 else
  if (select count(*) from schoolnet_private.s6b_incident_evidence where incident_id=p_incident_id)>=20
  or (select count(*) from schoolnet_private.s6b_incident_evidence where incident_id=p_incident_id and (state='ready' or (state='reserved' and expires_at>clock_timestamp())))>=5
  then raise exception 'Limite de pièces atteinte' using errcode='PT409';end if;
  insert into schoolnet_private.s6b_incident_evidence(incident_id,uploader_id,operation_id,label,mime,byte_size,sha256)
  values(p_incident_id,auth.uid(),p_operation_id,p_label,p_mime,p_size,p_sha256) returning * into e;
  insert into schoolnet_private.s6b_evidence_events(evidence_id,action,actor_id) values(e.id,'reserved',auth.uid());
 end if;
 return jsonb_build_object('id',e.id,'path',e.object_path,'state',e.state);
end $$;
create function public.schoolnet_s6b_evidence_finalize(p_incident_id uuid,p_operation_id uuid,p_sha256 text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare e schoolnet_private.s6b_incident_evidence%rowtype; replayed boolean;
begin
 perform schoolnet_private.s6b_evidence_lock(p_incident_id);
 select * into e from schoolnet_private.s6b_incident_evidence where incident_id=p_incident_id and uploader_id=auth.uid() and operation_id=p_operation_id for update;
 if not found or e.sha256 is distinct from p_sha256 or e.state='withdrawn'
 or (e.state='reserved' and e.expires_at<=clock_timestamp())
 or not schoolnet_private.s6b_evidence_object_ok(e.object_path,e.byte_size,e.mime)
 then raise exception 'Pièce indisponible' using errcode='PT409';end if;
 replayed:=e.state='ready';
 if not replayed then
  update schoolnet_private.s6b_incident_evidence set state='ready',ready_at=clock_timestamp() where id=e.id;
  insert into schoolnet_private.s6b_evidence_events(evidence_id,action,actor_id) values(e.id,'ready',auth.uid());
 end if;
 return jsonb_build_object('id',e.id,'state','ready','replayed',replayed);
end $$;
create function public.schoolnet_s6b_evidence_list(p_incident_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 if not schoolnet_private.s6b_evidence_allowed(p_incident_id) then raise exception 'Accès refusé' using errcode='42501';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',id,'label',label,'mime',mime,'byte_size',byte_size,'state',state,
 'path',case when state='ready' and schoolnet_private.s6b_evidence_object_ok(object_path,byte_size,mime) then object_path end,
 'ready_at',ready_at,'withdrawn_at',withdrawn_at) order by created_at,id)
 from schoolnet_private.s6b_incident_evidence where incident_id=p_incident_id and state in ('ready','withdrawn')),'[]'::jsonb);
end $$;
create function public.schoolnet_s6b_evidence_withdraw(p_incident_id uuid,p_evidence_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare e schoolnet_private.s6b_incident_evidence%rowtype;
begin
 perform schoolnet_private.s6b_evidence_lock(p_incident_id);
 select * into e from schoolnet_private.s6b_incident_evidence where incident_id=p_incident_id and id=p_evidence_id for update;
 if not found or e.state='reserved' then raise exception 'Pièce indisponible' using errcode='PT409';end if;
 if e.state='ready' then
  update schoolnet_private.s6b_incident_evidence set state='withdrawn',withdrawn_at=clock_timestamp(),withdrawn_by=auth.uid() where id=e.id;
  insert into schoolnet_private.s6b_evidence_events(evidence_id,action,actor_id) values(e.id,'withdrawn',auth.uid());
 end if;
 return jsonb_build_object('id',e.id,'state','withdrawn','replayed',e.state='withdrawn');
end $$;
create function public.schoolnet_s6b_evidence_authorize(p_bucket text,p_name text)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
 select coalesce(p_bucket='schoolnet-incident-evidence',false) and exists(
 select 1 from schoolnet_private.s6b_incident_evidence e where e.object_path=p_name and e.state='ready'
 and schoolnet_private.s6b_evidence_allowed(e.incident_id)
 and schoolnet_private.s6b_evidence_object_ok(e.object_path,e.byte_size,e.mime))
$$;
revoke all on function schoolnet_private.s6b_evidence_bucket_ok(),schoolnet_private.s6b_evidence_allowed(uuid),schoolnet_private.s6b_evidence_lock(uuid),schoolnet_private.s6b_evidence_object_ok(text,integer,text) from public,anon,authenticated,service_role;
revoke all on function public.schoolnet_s6b_evidence_reserve(uuid,uuid,text,text,integer,text),public.schoolnet_s6b_evidence_finalize(uuid,uuid,text),public.schoolnet_s6b_evidence_list(uuid),public.schoolnet_s6b_evidence_withdraw(uuid,uuid),public.schoolnet_s6b_evidence_authorize(text,text) from public,anon,authenticated,service_role;
grant execute on function public.schoolnet_s6b_evidence_reserve(uuid,uuid,text,text,integer,text),public.schoolnet_s6b_evidence_finalize(uuid,uuid,text),public.schoolnet_s6b_evidence_list(uuid),public.schoolnet_s6b_evidence_withdraw(uuid,uuid),public.schoolnet_s6b_evidence_authorize(text,text) to authenticated;
