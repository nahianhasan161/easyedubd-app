-- ============================================================
-- 0012: lessons whose YouTube video is public open for everyone
-- ============================================================
-- PRODUCTION SAFETY (the app is live, old versions are installed):
--   * Additive only: two new columns with defaults and three new tables.
--     No existing column, row value or policy is changed.
--   * Nothing opens by itself. `auto_unlock` starts as false; an admin
--     turns it on in the app after seeing which lessons would open.
--   * Old app versions ignore the new columns and stay locked.
--   * Does not need 0002 or 0011. Re-runnable. All or nothing.
-- Apply by hand in the Supabase SQL editor AFTER review and a backup.
-- ============================================================

begin;

-- 0. Admin check ----------------------------------------------------
-- Same function as in 0002. The live database doesn't have it (seen in
-- the backup of 2026-12-31). Created only when missing.
do $do$
begin
  if to_regprocedure('public.is_admin()') is null then
    execute $f$
      create function public.is_admin()
      returns boolean
      language sql
      stable
      security definer
      set search_path = public
      as $body$
        select exists (
          select 1 from public.profiles
          where id = auth.uid() and role = 'admin'
        );
      $body$
    $f$;
  end if;
end
$do$;

-- 1. Lesson flags -------------------------------------------------
-- Same definition as in 0011, so the order of the two doesn't matter.
-- Set by an admin; the sync never touches it.
alter table public.lesson
  add column if not exists is_free_preview boolean not null default false;

-- Set only by the youtube-public-sync edge function.
alter table public.lesson
  add column if not exists youtube_public boolean not null default false;

-- A new video is locked again until the next check has looked at it.
create or replace function public.reset_youtube_public()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new."videoId" is distinct from old."videoId" then
    new.youtube_public := false;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_reset_youtube_public on public.lesson;
create trigger trg_reset_youtube_public
  before update of "videoId" on public.lesson
  for each row execute function public.reset_youtube_public();

-- 2. Result of the last check, one row per lesson ------------------
-- Kept out of `lesson`, so a check that changes nothing doesn't make
-- every phone reload its courses (cache_version trigger).
create table if not exists public.lesson_youtube_status (
  lesson_id text primary key,
  video_id text not null,
  -- 'public' | 'unlisted' | 'private' | 'missing' (deleted/private/bad link)
  privacy text not null,
  lesson_title text not null default '',
  course_title text not null default '',
  course_is_free boolean not null default false,
  -- A public video on the channel with the same title, when this
  -- lesson's own video is not public.
  public_copy_id text,
  checked_at timestamptz not null default now()
);

alter table public.lesson_youtube_status enable row level security;

drop policy if exists "lesson_youtube_status_admin_read" on public.lesson_youtube_status;
create policy "lesson_youtube_status_admin_read" on public.lesson_youtube_status
  for select using (public.is_admin());

-- 3. Settings and last run (single row) ----------------------------
create table if not exists public.youtube_sync_state (
  id int primary key default 1 check (id = 1),
  auto_unlock boolean not null default false,
  last_run_at timestamptz,
  last_error text
);

insert into public.youtube_sync_state (id) values (1) on conflict (id) do nothing;

alter table public.youtube_sync_state enable row level security;

drop policy if exists "youtube_sync_state_admin_read" on public.youtube_sync_state;
create policy "youtube_sync_state_admin_read" on public.youtube_sync_state
  for select using (public.is_admin());

-- 4. Password for the daily job ------------------------------------
-- No policies on purpose: only the server can read it.
create table if not exists public.youtube_sync_secret (
  id int primary key default 1 check (id = 1),
  token uuid not null default gen_random_uuid()
);

insert into public.youtube_sync_secret (id) values (1) on conflict (id) do nothing;

alter table public.youtube_sync_secret enable row level security;

commit;
