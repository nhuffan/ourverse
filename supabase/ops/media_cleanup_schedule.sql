-- Schedules the media-cleanup Edge Function every hour (operator step, once per environment).
-- Not a migration: the project URL and the secret differ per environment and must not be in the repo.
--
-- Before running:
--   1. supabase functions deploy media-cleanup --project-ref <ref>
--   2. supabase secrets set MEDIA_CLEANUP_SECRET=<64 hex chars> --project-ref <ref>
--      (e.g. `openssl rand -hex 32`; keep it out of shell history and chat)
-- Then run this in the SQL editor with :url and :secret replaced. Vault keeps both encrypted;
-- the cron job reads them at run time.
--
-- Check:   select status_code, created from net._http_response order by created desc limit 5;
-- Undo:    select cron.unschedule('media-cleanup');
--          delete from vault.secrets where name in ('media_cleanup_url', 'media_cleanup_secret');

create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;

select vault.create_secret(:'url', 'media_cleanup_url', 'Base URL for the media-cleanup job');
select vault.create_secret(:'secret', 'media_cleanup_secret', 'Bearer secret for the media-cleanup job');

select cron.schedule('media-cleanup', '17 * * * *', $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'media_cleanup_url')
           || '/functions/v1/media-cleanup',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name = 'media_cleanup_secret')),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000);
$$);
