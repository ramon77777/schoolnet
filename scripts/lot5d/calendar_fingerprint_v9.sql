-- Only in disposable calendar recipe; preserve_only skips the intentional DDL delta.
BEGIN READ ONLY;
SELECT format('SELECT %L, count(*), md5(coalesce(string_agg(to_jsonb(t)::text, E''\\n'' ORDER BY to_jsonb(t)::text),'''')) FROM %I.%I t;',
 n.nspname||'.'||c.relname,n.nspname,c.relname)
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname IN ('public','schoolnet_private','auth') AND c.relkind='r'
ORDER BY n.nspname,c.relname
\gexec
SELECT 'functions',md5(coalesce(string_agg(jsonb_build_array(n.nspname,p.oid::regprocedure::text,pg_get_functiondef(p.oid),p.proowner::regrole::text,
 (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type) FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a))::text,E'\n' ORDER BY n.nspname,p.oid::regprocedure::text),''))
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
WHERE n.nspname IN ('public','schoolnet_private','auth') AND p.prokind='f'
AND (NOT :'preserve_only'::boolean OR p.oid NOT IN (coalesce(to_regprocedure('public.admin_set_current_school_year(uuid)')::oid,0),coalesce(to_regprocedure('schoolnet_private.guard_school_year_calendar_v9()')::oid,0)));
SELECT 'tables',md5(string_agg(jsonb_build_array(n.nspname,c.relname,c.relowner::regrole::text,c.relrowsecurity,
 (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type) FROM aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) a))::text,E'\n' ORDER BY n.nspname,c.relname))
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname IN ('public','schoolnet_private','auth') AND c.relkind='r';
SELECT 'triggers',md5(string_agg(jsonb_build_array(pg_get_triggerdef(t.oid),t.tgenabled)::text,E'\n' ORDER BY t.tgrelid::regclass::text,t.tgname))
FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname IN ('public','schoolnet_private','auth') AND NOT t.tgisinternal
 AND (NOT :'preserve_only'::boolean OR t.tgname NOT IN ('zz_schoolnet_calendar_guard_v9','zz_schoolnet_calendar_truncate_v9'));
SELECT 'constraints',md5(string_agg(jsonb_build_array(c.conrelid::regclass::text,c.conname,pg_get_constraintdef(c.oid))::text,E'\n' ORDER BY c.conrelid::regclass::text,c.conname))
FROM pg_constraint c JOIN pg_namespace n ON n.oid=c.connamespace
WHERE n.nspname IN ('public','schoolnet_private','auth')
 AND (NOT :'preserve_only'::boolean OR c.conname <> 'schoolnet_year_dates_no_overlap_v9');
SELECT 'policies',md5(string_agg(to_jsonb(p)::text,E'\n' ORDER BY schemaname,tablename,policyname)) FROM pg_policies p WHERE schemaname IN ('public','schoolnet_private','auth');
SELECT 'schemas',md5(string_agg(jsonb_build_array(nspname,nspowner::regrole::text,
 (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.grantee,a.grantor,a.privilege_type) FROM aclexplode(coalesce(nspacl,acldefault('n',nspowner))) a))::text,E'\n' ORDER BY nspname)) FROM pg_namespace WHERE nspname IN ('public','schoolnet_private','auth');
COMMIT;
