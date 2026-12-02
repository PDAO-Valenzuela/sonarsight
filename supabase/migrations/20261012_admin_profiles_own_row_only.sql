-- Admins may only create or edit their OWN profile row.
-- Before this, any admin could insert or update another admin's display name.

drop policy if exists "Admins can insert profiles" on public.admin_profiles;
create policy "Admins can insert profiles"
on public.admin_profiles
for insert
to authenticated
with check (
  user_id = (select auth.uid())
  and exists (
    select 1
    from public.admin_users
    where admin_users.user_id = (select auth.uid())
  )
);

drop policy if exists "Admins can update profiles" on public.admin_profiles;
create policy "Admins can update profiles"
on public.admin_profiles
for update
to authenticated
using (
  user_id = (select auth.uid())
  and exists (
    select 1
    from public.admin_users
    where admin_users.user_id = (select auth.uid())
  )
)
with check (
  user_id = (select auth.uid())
  and exists (
    select 1
    from public.admin_users
    where admin_users.user_id = (select auth.uid())
  )
);
