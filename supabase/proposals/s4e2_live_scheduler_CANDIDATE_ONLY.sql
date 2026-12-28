-- CANDIDATE ONLY. Install only after a successful isolated provider rehearsal and explicit release approval.
-- pg_net is NOT installed on the current production DB. Do not silently install or change it.
-- Provision these three Vault secrets outside source control: schoolnet_live_worker_url,
-- schoolnet_live_worker_jwt (legacy gateway-compatible anon JWT), schoolnet_live_worker_secret
-- (>=32 random characters, same as Edge secret SCHOOLNET_LIVE_WORKER_SECRET).
BEGIN;
DO $f$
DECLARE v_url text;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_extension WHERE extname='pg_net')
 OR NOT EXISTS(SELECT 1 FROM pg_extension WHERE extname='pg_cron')
 OR NOT EXISTS(SELECT 1 FROM pg_extension WHERE extname='supabase_vault')
 THEN RAISE EXCEPTION 'E2_SCHEDULER_EXTENSIONS_REQUIRED'; END IF;
 IF (SELECT count(*) FROM vault.decrypted_secrets WHERE name IN('schoolnet_live_worker_url','schoolnet_live_worker_jwt','schoolnet_live_worker_secret'))<>3
 THEN RAISE EXCEPTION 'E2_SCHEDULER_VAULT_REQUIRED'; END IF;
 SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name='schoolnet_live_worker_url';
 IF v_url IS NULL OR v_url !~ '^https://[a-z0-9]+\.supabase\.co/functions/v1/schoolnet-live$'
 OR EXISTS(SELECT 1 FROM vault.decrypted_secrets WHERE name='schoolnet_live_worker_secret' AND length(decrypted_secret)<32)
 THEN RAISE EXCEPTION 'E2_SCHEDULER_CONFIGURATION_INVALID'; END IF;
 IF EXISTS(SELECT 1 FROM cron.job WHERE jobname='schoolnet-v9-s4e2-live-reconcile')
 THEN RAISE EXCEPTION 'E2_SCHEDULER_ALREADY_EXISTS'; END IF;
END $f$;
SELECT cron.schedule('schoolnet-v9-s4e2-live-reconcile','* * * * *',$job$
 SELECT net.http_post(
  url:=(SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name='schoolnet_live_worker_url'),
  headers:=jsonb_build_object('Content-Type','application/json','Authorization','Bearer '||(SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name='schoolnet_live_worker_jwt'),
   'apikey',(SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name='schoolnet_live_worker_jwt'),
   'x-schoolnet-live-worker',(SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name='schoolnet_live_worker_secret')),
  body:='{"context":"school","action":"reconcile"}'::jsonb,timeout_milliseconds:=90000);
$job$);
COMMIT;
