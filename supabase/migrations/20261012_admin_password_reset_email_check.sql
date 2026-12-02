-- Lets the admin web "Forgot password?" form reject emails that are not
-- registered admins before asking Supabase Auth to send a reset link.
-- Returns only true/false; it never exposes user ids or other accounts.

create or replace function public.is_admin_email(p_email text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.admin_users a
    join auth.users u on u.id = a.user_id
    where lower(u.email) = lower(trim(p_email))
      and u.deleted_at is null
  );
$$;

revoke all on function public.is_admin_email(text) from public;
grant execute on function public.is_admin_email(text) to anon, authenticated;
