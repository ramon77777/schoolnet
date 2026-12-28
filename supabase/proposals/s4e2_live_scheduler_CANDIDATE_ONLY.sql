-- CANDIDATE ONLY. Install after the isolated provider rehearsal, transport qualification and explicit release approval.
-- Use the synchronous http extension in schema extensions, NOT the pg_net request queue:
-- the available managed pg_net version allows application DB roles to read queued request headers.
-- Provision outside source control: schoolnet_live_worker_url, schoolnet_live_worker_jwt
-- (gateway-compatible legacy anon JWT), schoolnet_live_worker_secret (>=32 random characters,
-- matching Edge SCHOOLNET_LIVE_WORKER_SECRET). No plaintext credentials in the job.
BEGIN;
DO $f$
DECLARE v_url text;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_extension e JOIN pg_namespace n ON n.oid=e.extnamespace WHERE e.extname='http' AND n.nspname='extensions')
 OR NOT EXISTS(SELECT 1 FROM pg_extension WHERE extname='pg_cron')
 OR NOT EXISTS(SELECT 1 FROM pg_extension WHERE extname='supabase_vault')
 THEN RAISE EXCEPTION 'E2_SCHEDULER_EXTENSIONS_REQUIRED'; END IF;
 IF (SELECT count(*) FROM vault.decrypted_secrets WHERE name IN('schoolnet_live_worker_url','schoolnet_live_worker_jwt','schoolnet_live_worker_secret'))<>3
 THEN RAISE EXCEPTION 'E2_SCHEDULER_VAULT_REQUIRED'; END IF;
 SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name='schoolnet_live_worker_url';
 IF v_url IS NULL OR v_url !~ '^https://[a-z0-9]+\.supabase\.co/functions/v1/schoolnet-live$'
 OR EXISTS(SELECT 1 FROM vault.decrypted_secrets WHERE name='schoolnet_live_worker_secret' AND length(decrypted_secret)<32)
 OR EXISTS(SELECT 1 FROM vault.decrypted_secrets WHERE name='schoolnet_live_worker_jwt' AND (decrypted_secret IS NULL OR decrypted_secret !~ '^eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$'))
 THEN RAISE EXCEPTION 'E2_SCHEDULER_CONFIGURATION_INVALID'; END IF;
 IF has_table_privilege('anon','vault.decrypted_secrets','SELECT') OR has_table_privilege('authenticated','vault.decrypted_secrets','SELECT') THEN RAISE EXCEPTION 'E2_SCHEDULER_VAULT_EXPOSED'; END IF;
 IF EXISTS(SELECT 1 FROM cron.job WHERE jobname='schoolnet-v9-s4e2-live-reconcile')
 THEN RAISE EXCEPTION 'E2_SCHEDULER_ALREADY_EXISTS'; END IF;
END $f$;
SELECT cron.schedule('schoolnet-v9-s4e2-live-reconcile','* * * * *',$job$
DO $worker$
DECLARE v_url text; v_jwt text; v_secret text; v_status integer;
BEGIN
 SELECT max(decrypted_secret) FILTER (WHERE name='schoolnet_live_worker_url'),
        max(decrypted_secret) FILTER (WHERE name='schoolnet_live_worker_jwt'),
        max(decrypted_secret) FILTER (WHERE name='schoolnet_live_worker_secret')
 INTO v_url,v_jwt,v_secret
 FROM vault.decrypted_secrets WHERE name IN ('schoolnet_live_worker_url','schoolnet_live_worker_jwt','schoolnet_live_worker_secret');
 IF v_url IS NULL OR v_url !~ '^https://[a-z0-9]+\.supabase\.co/functions/v1/schoolnet-live$' OR v_jwt IS NULL OR v_secret IS NULL OR length(v_secret)<32 THEN RAISE EXCEPTION 'E2_SCHEDULER_CONFIGURATION_INVALID'; END IF;
 PERFORM extensions.http_reset_curlopt();
 PERFORM extensions.http_set_curlopt('CURLOPT_TIMEOUT_MS','90000');
 SELECT (extensions.http(ROW('POST',v_url,ARRAY[extensions.http_header('Authorization','Bearer '||v_jwt),extensions.http_header('apikey',v_jwt),extensions.http_header('x-schoolnet-live-worker',v_secret)],'application/json','{"context":"school","action":"reconcile"}')::extensions.http_request)).status INTO v_status;
 PERFORM extensions.http_reset_curlopt();
 IF v_status IS DISTINCT FROM 200 THEN RAISE EXCEPTION 'E2_WORKER_HTTP_%',v_status; END IF;
END $worker$;
$job$);
COMMIT;
