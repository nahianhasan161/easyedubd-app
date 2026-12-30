-- ============================================================
-- 0013: run youtube-public-sync every day at 04:00 Bangladesh time
-- ============================================================
-- Run AFTER 0012 and after the edge function is deployed.
-- The project ref below (ahpjolbwqoxoqebofqny) is the live EEB project.
-- The app works without this; admins can also press "Check now".
-- To stop it: select cron.unschedule('youtube-public-sync');
-- ============================================================

create extension if not exists pg_cron;
create extension if not exists pg_net;

-- Same name = the old schedule is replaced. 22:00 UTC = 04:00 in Dhaka.
select cron.schedule(
  'youtube-public-sync',
  '0 22 * * *',
  $job$
  select net.http_post(
    url := 'https://ahpjolbwqoxoqebofqny.supabase.co/functions/v1/youtube-public-sync',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-token', (select token::text from public.youtube_sync_secret where id = 1)
    ),
    body := '{"action":"check"}'::jsonb,
    timeout_milliseconds := 60000
  );
  $job$
);
