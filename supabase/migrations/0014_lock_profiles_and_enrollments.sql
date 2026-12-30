-- ============================================================
-- 0014: students can only see and change their own profile
-- ============================================================
-- WHY: the live rules let any signed-in user change any profile, the
-- `role` included (so anyone could become admin), and let anyone read
-- every profile (name, phone, email) and every enrollment.
--
-- PRODUCTION SAFETY:
--   * Replaces 4 access rules. No table, column or row is changed.
--   * Checked against the app code of 51faac0, 5646751, a86dc8d, d6d200e
--     and d4777cf: the student side only uses its own profile and its own
--     enrollments; everything else is on the admin screens.
--   * Old apps send `role` when saving a profile. That must not fail, so
--     a student's `role` is quietly kept as it was.
--   * Section 5 tries it as a student, as an admin and signed out. If any
--     check fails, the whole file is undone. Its test edits are undone too.
--   * Undo: see the end of the file.
-- Apply by hand in the Supabase SQL editor AFTER 0012 and a backup.
-- ============================================================

begin;

-- 1. Admin check (from 0002/0012) must exist ------------------------
do $$
begin
  if to_regprocedure('public.is_admin()') is null then
    raise exception 'Run 0012 first: public.is_admin() is missing';
  end if;
end
$$;

-- 2. Only an admin can change a role --------------------------------
-- auth.uid() is null for the dashboard, the server and the signup trigger.
create or replace function public.protect_profile_role()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    if tg_op = 'INSERT' then
      new.role := 'user';
    else
      new.role := old.role;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_protect_profile_role on public.profiles;
create trigger trg_protect_profile_role
  before insert or update on public.profiles
  for each row execute function public.protect_profile_role();

-- 3. Profiles: own row, or admin ------------------------------------
drop policy if exists "profiles_read_own_or_admin" on public.profiles;
create policy "profiles_read_own_or_admin" on public.profiles
  for select to authenticated
  using (id = (select auth.uid()) or (select public.is_admin()));

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own" on public.profiles
  for insert to authenticated
  with check (id = (select auth.uid()));

drop policy if exists "profiles_update_own_or_admin" on public.profiles;
create policy "profiles_update_own_or_admin" on public.profiles
  for update to authenticated
  using (id = (select auth.uid()) or (select public.is_admin()))
  with check (id = (select auth.uid()) or (select public.is_admin()));

drop policy if exists "Enable read access for all users" on public.profiles;
drop policy if exists "Enable insert for authenticated users only" on public.profiles;
drop policy if exists "auth can update any fields" on public.profiles;

-- 4. Enrollments: own rows ("All Admin" already covers admins) -------
drop policy if exists "enrollments_read_own" on public.enrollments;
create policy "enrollments_read_own" on public.enrollments
  for select to authenticated
  using (profile_id = (select auth.uid()));

drop policy if exists "Enable read access for all users" on public.enrollments;

-- 5. Try it. Everything inside is undone; a failed check undoes all --
do $$
declare
  v_student uuid;
  v_other uuid;
  v_admin uuid;
  v_profiles bigint;
  v_enrollments bigint;
  v_own bigint;
  n bigint;
  r text;
begin
  select p.id into v_student from public.profiles p
    where p.role = 'user'
      and exists (select 1 from public.enrollments e where e.profile_id = p.id)
    order by p.created_at limit 1;
  select id into v_other from public.profiles
    where role = 'user' and id <> v_student order by created_at desc limit 1;
  select id into v_admin from public.profiles
    where role = 'admin' order by created_at limit 1;
  if v_student is null or v_other is null or v_admin is null then
    raise exception 'CHECK 0: no student or admin to test with';
  end if;
  select count(*) into v_profiles from public.profiles;
  select count(*) into v_enrollments from public.enrollments;
  select count(*) into v_own from public.enrollments where profile_id = v_student;

  begin
    -- As a student
    perform set_config('request.jwt.claim.sub', v_student::text, true);
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_student, 'role', 'authenticated')::text, true);
    execute 'set local role authenticated';

    select count(*) into n from public.profiles;
    if n <> 1 then raise exception 'CHECK 1: student sees % profiles', n; end if;

    select count(*) into n from public.enrollments;
    if n <> v_own then raise exception 'CHECK 2: student sees % enrollments, not %', n, v_own; end if;

    update public.profiles set role = 'admin' where id = v_student;
    get diagnostics n = row_count;
    if n <> 1 then raise exception 'CHECK 3: student cannot save own profile'; end if;
    select role into r from public.profiles where id = v_student;
    if r <> 'user' then raise exception 'CHECK 4: student became %', r; end if;

    update public.profiles set full_name = 'x' where id = v_other;
    get diagnostics n = row_count;
    if n <> 0 then raise exception 'CHECK 5: student changed another profile'; end if;

    -- The way the app saves a profile
    insert into public.profiles (id, full_name, role) values (v_student, 'x', 'admin')
      on conflict (id) do update
      set full_name = excluded.full_name, role = excluded.role;
    select role into r from public.profiles where id = v_student and full_name = 'x';
    if r is distinct from 'user' then raise exception 'CHECK 6: app save gave role %', r; end if;

    -- As an admin
    perform set_config('request.jwt.claim.sub', v_admin::text, true);
    perform set_config('request.jwt.claims',
      json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);

    select count(*) into n from public.profiles;
    if n <> v_profiles then raise exception 'CHECK 7: admin sees % of % profiles', n, v_profiles; end if;
    select count(*) into n from public.enrollments;
    if n <> v_enrollments then raise exception 'CHECK 8: admin sees % of % enrollments', n, v_enrollments; end if;
    update public.profiles set role = 'admin' where id = v_other;
    select role into r from public.profiles where id = v_other;
    if r <> 'admin' then raise exception 'CHECK 9: admin cannot change a role'; end if;

    -- Signed out
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claims', '', true);
    execute 'set local role anon';
    select count(*) into n from public.profiles;
    if n <> 0 then raise exception 'CHECK 10: signed out sees % profiles', n; end if;
    select count(*) into n from public.enrollments;
    if n <> 0 then raise exception 'CHECK 11: signed out sees % enrollments', n; end if;

    raise exception 'undo the test edits' using errcode = 'EE001';
  exception
    when sqlstate 'EE001' then null;
  end;
end
$$;

commit;

select 'DONE: profiles and enrollments are locked, all 11 checks passed' as result;

-- ============================================================
-- UNDO (puts the old, open rules back; only if an app breaks):
--   create policy "Enable read access for all users" on public.profiles for select using (true);
--   create policy "Enable insert for authenticated users only" on public.profiles for insert to authenticated with check (true);
--   create policy "auth can update any fields" on public.profiles for update to authenticated using (true) with check (true);
--   create policy "Enable read access for all users" on public.enrollments for select using (true);
-- Keep trg_protect_profile_role: it alone stops people becoming admin.
-- ============================================================
