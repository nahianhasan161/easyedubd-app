-- ============================================================
-- Course bundles (price + RLS) and "continue watching" state
-- ============================================================
-- 1. `bundle.price`: bundles had no price, so the app couldn't show
--    one. Stored like `course.price` (x100, the app divides by 100).
-- 2. RLS on `bundle` / `bundle_courses`: anyone signed in can read the
--    catalog, only admins (public.is_admin()) can write it. Existing
--    policies with other names are left alone (permissive policies OR).
-- 3. `lesson_watch_state`: per (user, lesson) playback position, so the
--    dashboard can offer "Continue watching" on any device. NOT tracked
--    by cache_version (it changes while a video plays).
--
-- SAFETY: additive and idempotent. No data is changed or dropped.
-- ============================================================

-- 1. Bundle price ------------------------------------------------
alter table public.bundle
  add column if not exists price numeric
  check (price is null or price >= 0);

-- 2. Bundle RLS --------------------------------------------------
alter table public.bundle enable row level security;
alter table public.bundle_courses enable row level security;

drop policy if exists "bundle_read_all" on public.bundle;
create policy "bundle_read_all" on public.bundle
  for select using (true);

drop policy if exists "bundle_admin_write" on public.bundle;
create policy "bundle_admin_write" on public.bundle
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists "bundle_courses_read_all" on public.bundle_courses;
create policy "bundle_courses_read_all" on public.bundle_courses
  for select using (true);

drop policy if exists "bundle_courses_admin_write" on public.bundle_courses;
create policy "bundle_courses_admin_write" on public.bundle_courses
  for all using (public.is_admin()) with check (public.is_admin());

create index if not exists bundle_courses_bundle_id_idx
  on public.bundle_courses (bundle_id);
create index if not exists bundle_courses_course_id_idx
  on public.bundle_courses (course_id);

-- 3. Watch state -------------------------------------------------
-- lesson_id is text (like lesson_progress) so it works for bigint or
-- uuid lesson ids; no FK for that reason.
create table if not exists public.lesson_watch_state (
  profile_id uuid not null default auth.uid()
    references auth.users (id) on delete cascade,
  lesson_id text not null,
  course_id bigint not null,
  position_seconds integer not null default 0 check (position_seconds >= 0),
  duration_seconds integer not null default 0 check (duration_seconds >= 0),
  updated_at timestamptz not null default now(),
  primary key (profile_id, lesson_id)
);

create index if not exists lesson_watch_state_recent_idx
  on public.lesson_watch_state (profile_id, updated_at desc);

alter table public.lesson_watch_state enable row level security;

drop policy if exists "watch_state_select_own" on public.lesson_watch_state;
create policy "watch_state_select_own" on public.lesson_watch_state
  for select using (auth.uid() = profile_id);

drop policy if exists "watch_state_insert_own" on public.lesson_watch_state;
create policy "watch_state_insert_own" on public.lesson_watch_state
  for insert with check (auth.uid() = profile_id);

drop policy if exists "watch_state_update_own" on public.lesson_watch_state;
create policy "watch_state_update_own" on public.lesson_watch_state
  for update using (auth.uid() = profile_id) with check (auth.uid() = profile_id);

drop policy if exists "watch_state_delete_own" on public.lesson_watch_state;
create policy "watch_state_delete_own" on public.lesson_watch_state
  for delete using (auth.uid() = profile_id);
