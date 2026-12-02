-- Run once on the live PDAO project.
-- Tables exist, but the Data API was not given permission to use them.
-- Also removes the one connectivity-check feedback row created during setup.

grant select on table public.admin_users to authenticated;
grant select, insert, update on table public.admin_profiles to authenticated;
grant select, update on table public.user_reports to authenticated;
grant select, insert on table public.activity_logs to authenticated;
grant insert on table public.activity_logs to anon;

do $$
begin
  if exists (
    select 1 from pg_class
    where relkind = 'S' and relname = 'activity_logs_id_seq'
  ) then
    execute 'grant usage, select on sequence public.activity_logs_id_seq to anon, authenticated';
  end if;
end
$$;

delete from public.user_reports
where source_ref = 'api-check'
  and report_text = 'Connectivity check from setup. Please ignore.';
