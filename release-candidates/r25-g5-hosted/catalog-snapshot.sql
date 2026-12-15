WITH rels AS MATERIALIZED (
 SELECT c.oid,n.nspname||'.'||c.relname AS name,c.relkind,c.relowner,c.relacl,c.relrowsecurity,c.relforcerowsecurity,c.relpersistence
 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
 WHERE c.relkind IN ('r','p','v','m','f','S') AND
 (n.nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private') OR
  (n.nspname||'.'||c.relname) IN ('auth.users','auth.sessions','storage.buckets','storage.objects'))
), routines AS MATERIALIZED (
 SELECT p.*,n.nspname||'.'||p.proname AS name
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private') AND p.prokind IN ('f','p')
), metadata(kind,k,v) AS (
 SELECT 'schema',nspname::text,jsonb_build_array(pg_get_userbyid(nspowner),nspacl::text) FROM pg_namespace WHERE nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private','auth','storage')
 UNION ALL SELECT 'relation',name,jsonb_build_array(relkind,pg_get_userbyid(relowner),relacl::text,relrowsecurity,relforcerowsecurity,relpersistence,CASE WHEN relkind IN ('v','m') THEN pg_get_viewdef(oid) END) FROM rels
 UNION ALL SELECT 'column',r.name||'.'||a.attname,jsonb_build_array(a.attnum,format_type(a.atttypid,a.atttypmod),a.attnotnull,a.attidentity,a.attgenerated,a.attacl::text,pg_get_expr(d.adbin,d.adrelid)) FROM rels r JOIN pg_attribute a ON a.attrelid=r.oid AND a.attnum>0 AND NOT a.attisdropped LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum
 UNION ALL SELECT 'constraint',r.name||'.'||c.conname,jsonb_build_array(pg_get_constraintdef(c.oid),c.convalidated,c.condeferrable,c.condeferred) FROM rels r JOIN pg_constraint c ON c.conrelid=r.oid
 UNION ALL SELECT 'index',r.name||'.'||i.relname,jsonb_build_array(pg_get_indexdef(i.oid),x.indisvalid,x.indisready) FROM rels r JOIN pg_index x ON x.indrelid=r.oid JOIN pg_class i ON i.oid=x.indexrelid
 UNION ALL SELECT 'trigger',r.name||'.'||t.tgname,jsonb_build_array(pg_get_triggerdef(t.oid),t.tgenabled) FROM rels r JOIN pg_trigger t ON t.tgrelid=r.oid AND NOT t.tgisinternal
 UNION ALL SELECT 'policy',r.name||'.'||p.polname,jsonb_build_array(p.polcmd,p.polpermissive,p.polroles::text,pg_get_expr(p.polqual,p.polrelid),pg_get_expr(p.polwithcheck,p.polrelid)) FROM rels r JOIN pg_policy p ON p.polrelid=r.oid
 UNION ALL SELECT 'routine',name||'('||pg_get_function_identity_arguments(oid)||')',jsonb_build_array(pg_get_userbyid(proowner),proacl::text,pg_get_functiondef(oid)) FROM routines
 UNION ALL SELECT 'enum',n.nspname||'.'||t.typname||'.'||e.enumlabel,jsonb_build_array(e.enumsortorder) FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace JOIN pg_enum e ON e.enumtypid=t.oid WHERE n.nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private')
 UNION ALL SELECT 'default_acl',pg_get_userbyid(d.defaclrole)||':'||coalesce(n.nspname,'*')||':'||d.defaclobjtype::text,jsonb_build_array(d.defaclacl::text) FROM pg_default_acl d LEFT JOIN pg_namespace n ON n.oid=d.defaclnamespace WHERE d.defaclnamespace=0 OR n.nspname IN ('public','schoolnet_private','schoolnet_pdf_worker_private')
 UNION ALL SELECT 'extension',extname::text,jsonb_build_array(extversion) FROM pg_extension
)
SELECT jsonb_build_object(
 'catalog_sha256',encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_array(kind,k,v) ORDER BY kind COLLATE "C",k COLLATE "C")::text,'[]'),'UTF8')),'hex'),
 'entries',count(*),'relations',(SELECT count(*) FROM rels),'routines',(SELECT count(*) FROM routines),
 'database',current_database(),'role',current_user,'version_num',current_setting('server_version_num'),
 'r25_routine_collisions',(SELECT count(*) FROM routines WHERE name LIKE 'schoolnet_private.r25\_%' ESCAPE '\' OR name LIKE 'public.schoolnet_bulletin_r25\_%' ESCAPE '\' OR name IN ('public.schoolnet_bulletin_publication_configuration','public.schoolnet_bulletin_publication_configure','public.schoolnet_bulletin_publication_config_history')),
 'r25_relation_collisions',(SELECT count(*) FROM rels WHERE name LIKE 'schoolnet_private.school_bulletin_r25\_%' ESCAPE '\' OR name IN ('schoolnet_private.school_bulletin_publication_config_versions','schoolnet_private.school_bulletin_publication_bindings','schoolnet_private.school_bulletin_publication_windows','schoolnet_private.school_bulletin_publication_pending_events','schoolnet_private.school_bulletin_publication_receipts','schoolnet_private.school_bulletin_publication_final_events')),
 'private_usage',jsonb_build_object('anon',has_schema_privilege('anon','schoolnet_private','USAGE'),'authenticated',has_schema_privilege('authenticated','schoolnet_private','USAGE'),'service_role',has_schema_privilege('service_role','schoolnet_private','USAGE')),
 'pdf_bucket_ok',coalesce((SELECT NOT public AND file_size_limit=1048576 AND allowed_mime_types=ARRAY['application/pdf']::text[] FROM storage.buckets WHERE id='schoolnet-v2-pilot-private-pdf'),false)
) AS snapshot FROM metadata
