  -- Supabase production schema for the SonarSight web/admin side.
  -- Designed for typed values, RLS, and audit-friendly logging.

  create extension if not exists pgcrypto;

  do $$
  begin
    if not exists (select 1 from pg_type where typname = 'report_category') then
      create type report_category as enum ('bug', 'suggestion', 'usability', 'general');
    end if;

    if not exists (select 1 from pg_type where typname = 'report_sentiment') then
      create type report_sentiment as enum ('pending_analysis', 'positive', 'neutral', 'negative');
    end if;

    if not exists (select 1 from pg_type where typname = 'activity_event_type') then
      create type activity_event_type as enum (
        'login',
        'logout',
        'report_created',
        'report_updated',
        'report_reviewed',
        'admin_action',
        'other'
      );
    end if;
  end
  $$;

  create table if not exists admin_users (
    user_id uuid primary key references auth.users(id) on delete cascade,
    created_at timestamptz not null default now()
  );

  create table if not exists admin_profiles (
    user_id uuid primary key references admin_users(user_id) on delete cascade,
    display_name text not null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
  );

  create table if not exists user_reports (
    id uuid primary key default gen_random_uuid(),
    source_ref text not null,
    category report_category not null,
    report_text text not null check (char_length(trim(report_text)) > 0),
    device text,
    app_version text,
    screen text,
    user_context text,
    network text,
    vision_type text,
    sentiment report_sentiment not null default 'pending_analysis',
    sentiment_score numeric(5,4) check (sentiment_score is null or (sentiment_score >= 0 and sentiment_score <= 1)),
    is_read boolean not null default false,
    reviewed_by uuid references admin_users(user_id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
  );

  alter table user_reports add column if not exists reviewed_by uuid references admin_users(user_id) on delete set null;
  alter table user_reports add column if not exists device text;
  alter table user_reports add column if not exists app_version text;
  alter table user_reports add column if not exists screen text;
  alter table user_reports add column if not exists user_context text;
  alter table user_reports add column if not exists network text;
  alter table user_reports add column if not exists vision_type text;
  alter table user_reports drop column if exists location;

  create table if not exists activity_logs (
    id bigint generated always as identity primary key,
    event_type activity_event_type not null,
    admin_id uuid references admin_users(user_id) on delete set null,
    user_report_id uuid references user_reports(id) on delete set null,
    ip_address inet,
    metadata jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now()
  );

  create or replace function set_updated_at()
  returns trigger
  language plpgsql
  set search_path = public
  as $$
  begin
    new.updated_at = now();
    return new;
  end;
  $$;

  drop function if exists public.submit_user_report(text, text, text, text, text, text, text, text);
  drop function if exists public.submit_user_report(text, text, text, text, text, text, text, text, text);

  create or replace function public.submit_user_report(
    p_source_ref text,
    p_category text,
    p_report_text text,
    p_device text default null,
    p_app_version text default null,
    p_screen text default null,
    p_user_context text default null,
    p_network text default null,
    p_vision_type text default null
  )
  returns table (id uuid)
  language plpgsql
  security definer
  set search_path = public
  as $$
  declare
    v_source text := trim(coalesce(p_source_ref, ''));
    v_device text := nullif(trim(coalesce(p_device, '')), '');
    v_recent int;
  begin
    if v_source is null or char_length(v_source) not between 1 and 80 then
      raise exception 'invalid source_ref';
    end if;

    if p_category is null or lower(trim(p_category)) not in ('bug', 'suggestion', 'usability', 'general') then
      raise exception 'invalid category';
    end if;

    if p_report_text is null or char_length(trim(p_report_text)) not between 3 and 2000 then
      raise exception 'invalid report_text';
    end if;

    if coalesce(char_length(p_device), 0) > 120 then
      raise exception 'invalid device';
    end if;

    if coalesce(char_length(p_app_version), 0) > 40 then
      raise exception 'invalid app_version';
    end if;

    if coalesce(char_length(p_screen), 0) > 80 then
      raise exception 'invalid screen';
    end if;

    if coalesce(char_length(p_user_context), 0) > 120 then
      raise exception 'invalid user_context';
    end if;

    if coalesce(char_length(p_network), 0) > 40 then
      raise exception 'invalid network';
    end if;

    if coalesce(char_length(p_vision_type), 0) > 40 then
      raise exception 'invalid vision_type';
    end if;

    select count(*)::int into v_recent
    from public.user_reports
    where source_ref = v_source
      and created_at > now() - interval '15 minutes';
    if v_recent >= 5 then
      raise exception 'rate limit exceeded';
    end if;

    if v_device is not null then
      select count(*)::int into v_recent
      from public.user_reports
      where device = v_device
        and created_at > now() - interval '15 minutes';
      if v_recent >= 8 then
        raise exception 'rate limit exceeded';
      end if;
    end if;

    return query
    insert into public.user_reports (
      source_ref,
      category,
      report_text,
      device,
      app_version,
      screen,
      user_context,
      network,
      vision_type
    )
    values (
      v_source,
      lower(trim(p_category))::report_category,
      trim(p_report_text),
      v_device,
      nullif(trim(coalesce(p_app_version, '')), ''),
      nullif(trim(coalesce(p_screen, '')), ''),
      nullif(trim(coalesce(p_user_context, '')), ''),
      nullif(trim(coalesce(p_network, '')), ''),
      nullif(trim(coalesce(p_vision_type, '')), '')
    )
    returning user_reports.id;
  end;
  $$;

  revoke all on function public.submit_user_report(text, text, text, text, text, text, text, text, text) from public;
  grant execute on function public.submit_user_report(text, text, text, text, text, text, text, text, text) to anon;
  grant execute on function public.submit_user_report(text, text, text, text, text, text, text, text, text) to authenticated;

  drop trigger if exists trg_user_reports_updated_at on user_reports;
  create trigger trg_user_reports_updated_at
  before update on user_reports
  for each row
  execute function set_updated_at();

  create or replace function public.stamp_user_report_review()
  returns trigger
  language plpgsql
  set search_path = public
  as $$
  declare
    v_uid uuid := auth.uid();
  begin
    if new.is_read and not old.is_read
       and v_uid is not null
       and exists (select 1 from public.admin_users where user_id = v_uid) then
      new.reviewed_by = v_uid;
    end if;
    return new;
  end;
  $$;

  drop trigger if exists trg_user_reports_reviewed_by on user_reports;
  create trigger trg_user_reports_reviewed_by
  before update on user_reports
  for each row
  execute function public.stamp_user_report_review();

  drop trigger if exists trg_admin_profiles_updated_at on admin_profiles;
  create trigger trg_admin_profiles_updated_at
  before update on admin_profiles
  for each row
  execute function set_updated_at();

  create index if not exists idx_user_reports_created_at
    on user_reports (created_at desc);

  create index if not exists idx_user_reports_is_read_created_at
    on user_reports (is_read, created_at desc);

  create index if not exists idx_user_reports_category_created_at
    on user_reports (category, created_at desc);

  create index if not exists idx_activity_logs_created_at
    on activity_logs (created_at desc);

  create index if not exists idx_activity_logs_admin_id_created_at
    on activity_logs (admin_id, created_at desc);

  create index if not exists idx_activity_logs_event_type_created_at
    on activity_logs (event_type, created_at desc);

  create index if not exists idx_activity_logs_user_report_id
    on activity_logs (user_report_id);

  create index if not exists idx_user_reports_reviewed_by
    on user_reports (reviewed_by);

  alter table admin_users enable row level security;
  alter table admin_profiles enable row level security;
  alter table user_reports enable row level security;
  alter table activity_logs enable row level security;
  alter table user_reports no force row level security;

  drop policy if exists "Admins can view their own admin record" on admin_users;
  create policy "Admins can view their own admin record"
  on admin_users
  for select
  to authenticated
  using ((select auth.uid()) is not null and (select auth.uid()) = user_id);

  drop policy if exists "Admins can view profiles" on admin_profiles;
  create policy "Admins can view profiles"
  on admin_profiles
  for select
  to authenticated
  using (
    exists (
      select 1
      from admin_users
      where admin_users.user_id = (select auth.uid())
    )
  );

  drop policy if exists "Admins can insert profiles" on admin_profiles;
  create policy "Admins can insert profiles"
  on admin_profiles
  for insert
  to authenticated
  with check (
    exists (
      select 1
      from admin_users
      where admin_users.user_id = (select auth.uid())
    )
  );

  drop policy if exists "Admins can update profiles" on admin_profiles;
  create policy "Admins can update profiles"
  on admin_profiles
  for update
  to authenticated
  using (
    exists (
      select 1
      from admin_users
      where admin_users.user_id = (select auth.uid())
    )
  )
  with check (
    exists (
      select 1
      from admin_users
      where admin_users.user_id = (select auth.uid())
    )
  );

  drop policy if exists "Admins can view reports" on user_reports;
  create policy "Admins can view reports"
  on user_reports
  for select
  to authenticated
  using (
    exists (
      select 1
      from admin_users
      where admin_users.user_id = (select auth.uid())
    )
  );

  -- Mobile inserts must use submit_user_report RPC (security definer).
  drop policy if exists "Anon can insert reports" on user_reports;
  drop policy if exists "Authenticated can insert reports" on user_reports;
  drop policy if exists "Public can insert reports" on user_reports;
  drop policy if exists "allow_anon_insert_user_reports" on user_reports;
  revoke insert on table public.user_reports from anon;
  revoke insert on table public.user_reports from authenticated;

  drop policy if exists "Admins can update reports" on user_reports;
  create policy "Admins can update reports"
  on user_reports
  for update
  to authenticated
  using (
    exists (
      select 1
      from admin_users
      where admin_users.user_id = (select auth.uid())
    )
  )
  with check (
    exists (
      select 1
      from admin_users
      where admin_users.user_id = (select auth.uid())
    )
  );

  drop policy if exists "Admins can view activity logs" on activity_logs;
  create policy "Admins can view activity logs"
  on activity_logs
  for select
  to authenticated
  using (
    exists (
      select 1
      from admin_users
      where admin_users.user_id = (select auth.uid())
    )
  );

  drop policy if exists "Admins can insert activity logs" on activity_logs;
  create policy "Admins can insert activity logs"
  on activity_logs
  for insert
  to authenticated
  with check (
    exists (
      select 1
      from admin_users
      where admin_users.user_id = (select auth.uid())
    )
  );

  drop policy if exists "Anon can insert failed login logs" on activity_logs;
  create policy "Anon can insert failed login logs"
  on activity_logs
  for insert
  to anon
  with check (
    event_type = 'other'
    and admin_id is null
    and (metadata->>'action') = 'login_failed'
  );

  -- Counterfeit incident intake (admin read/update; mobile insert via RPC only)
  create table if not exists public.counterfeit_reports (
    id uuid primary key default gen_random_uuid(),
    case_number text not null unique,
    barangay text not null,
    venue_type text,
    source_location text,
    incident_when text,
    narrative text not null,
    vision_type text,
    is_anonymous boolean not null default true,
    reporter_name text,
    contact_phone text,
    status text not null default 'Pending',
    finding text,
    field_assessment text,
    assigned_officer text,
    transmittal_slip text,
    handled_by uuid references admin_users(user_id) on delete set null,
    reporter_updated_at timestamptz,
    status_updated_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    constraint counterfeit_reports_status_check
      check (status in ('Pending', 'In Review', 'Closed')),
    constraint counterfeit_reports_case_number_len
      check (char_length(trim(case_number)) between 8 and 40),
    constraint counterfeit_reports_barangay_len
      check (char_length(trim(barangay)) between 2 and 80)
  );

  -- One case lists one or more questioned bills / coins.
  create table if not exists public.counterfeit_items (
    id uuid primary key default gen_random_uuid(),
    counterfeit_report_id uuid not null
      references public.counterfeit_reports(id) on delete cascade,
    denomination integer not null
      check (denomination in (1, 5, 10, 20, 50, 100, 200, 500, 1000)),
    instrument_type text not null check (instrument_type in ('note', 'coin')),
    quantity integer not null default 1 check (quantity between 1 and 99),
    created_at timestamptz not null default now()
  );

  -- Investigator notes and status-change timeline entries.
  create table if not exists public.case_notes (
    id uuid primary key default gen_random_uuid(),
    counterfeit_report_id uuid not null
      references public.counterfeit_reports(id) on delete cascade,
    admin_id uuid default auth.uid()
      references public.admin_users(user_id) on delete set null,
    entry_type text not null check (entry_type in ('note', 'timeline')),
    label text check (label is null or char_length(label) <= 80),
    body text not null check (char_length(trim(body)) between 1 and 2000),
    created_at timestamptz not null default now()
  );

  -- Reporter photo (uploaded_by is null) and admin evidence photos.
  create table if not exists public.case_photos (
    id uuid primary key default gen_random_uuid(),
    counterfeit_report_id uuid not null
      references public.counterfeit_reports(id) on delete cascade,
    uploaded_by uuid default auth.uid()
      references public.admin_users(user_id) on delete set null,
    photo_url text not null check (char_length(photo_url) > 0),
    created_at timestamptz not null default now()
  );

  alter table public.activity_logs add column if not exists counterfeit_report_id uuid
    references public.counterfeit_reports(id) on delete set null;

  create index if not exists idx_activity_logs_counterfeit_report_id
    on public.activity_logs (counterfeit_report_id);
  create index if not exists idx_counterfeit_reports_handled_by
    on public.counterfeit_reports (handled_by);
  create index if not exists idx_counterfeit_reports_created_at
    on public.counterfeit_reports (created_at desc);
  create index if not exists idx_counterfeit_reports_status_created_at
    on public.counterfeit_reports (status, created_at desc);
  create index if not exists idx_counterfeit_reports_barangay_created_at
    on public.counterfeit_reports (barangay, created_at desc);

  -- Phone-generated idempotency key; a retried submission reuses it.
  alter table public.counterfeit_reports add column if not exists client_ref uuid;
  create unique index if not exists counterfeit_reports_client_ref_key
    on public.counterfeit_reports (client_ref)
    where client_ref is not null;
  create index if not exists idx_counterfeit_items_report_id
    on public.counterfeit_items (counterfeit_report_id);
  create index if not exists idx_case_notes_report_id
    on public.case_notes (counterfeit_report_id, created_at);
  create index if not exists idx_case_notes_admin_id
    on public.case_notes (admin_id);
  create index if not exists idx_case_photos_report_id
    on public.case_photos (counterfeit_report_id, created_at);
  create index if not exists idx_case_photos_uploaded_by
    on public.case_photos (uploaded_by);

  drop trigger if exists trg_counterfeit_reports_updated_at on public.counterfeit_reports;
  create trigger trg_counterfeit_reports_updated_at
  before update on public.counterfeit_reports
  for each row
  execute function set_updated_at();

  create or replace function public.stamp_counterfeit_handling()
  returns trigger
  language plpgsql
  set search_path = public
  as $$
  declare
    v_uid uuid := auth.uid();
  begin
    if new.status is distinct from old.status then
      new.status_updated_at = now();
    end if;
    if v_uid is not null
       and exists (select 1 from public.admin_users where user_id = v_uid) then
      new.handled_by = v_uid;
    end if;
    return new;
  end;
  $$;

  drop trigger if exists trg_counterfeit_reports_handling on public.counterfeit_reports;
  create trigger trg_counterfeit_reports_handling
  before update on public.counterfeit_reports
  for each row
  execute function public.stamp_counterfeit_handling();

  -- Helpers for the intake functions (private schema: not callable via the API)
  create schema if not exists private;
  revoke all on schema private from public, anon, authenticated;

  create or replace function private.clip_text(p_value text, p_max integer)
  returns text
  language sql
  immutable
  set search_path = ''
  as $$
    select nullif(left(trim(coalesce(p_value, '')), greatest(coalesce(p_max, 0), 0)), '');
  $$;

  create or replace function private.safe_photo_url(p_url text)
  returns text
  language sql
  immutable
  set search_path = ''
  as $$
    select case
      when v is null then null
      when v ~* '(javascript:|data:|<|>)' then null
      when v !~* '^(https://|counterfeit/)' then null
      else v
    end
    from (select private.clip_text(p_url, 500) as v) s;
  $$;

  create or replace function private.replace_counterfeit_items(
    p_report_id uuid,
    p_items jsonb,
    p_fallback_denomination integer,
    p_fallback_instrument text
  )
  returns void
  language plpgsql
  set search_path = ''
  as $$
  declare
    v_allowed int[] := array[1, 5, 10, 20, 50, 100, 200, 500, 1000];
  begin
    delete from public.counterfeit_items where counterfeit_report_id = p_report_id;

    if jsonb_typeof(p_items) = 'array' then
      insert into public.counterfeit_items (counterfeit_report_id, denomination, instrument_type, quantity)
      select
        p_report_id,
        (e->>'denomination')::int,
        case when e->>'instrument_type' = 'coin' then 'coin' else 'note' end,
        least(99, greatest(1, coalesce(nullif(e->>'quantity', '')::int, 1)))
      from jsonb_array_elements(p_items) with ordinality as t(e, ord)
      where t.ord <= 12
        and (e->>'denomination') ~ '^[0-9]{1,4}$'
        and (e->>'denomination')::int = any (v_allowed)
        and coalesce(nullif(e->>'quantity', ''), '1') ~ '^[0-9]{1,3}$';
    end if;

    if not exists (select 1 from public.counterfeit_items where counterfeit_report_id = p_report_id) then
      insert into public.counterfeit_items (counterfeit_report_id, denomination, instrument_type, quantity)
      values (
        p_report_id,
        p_fallback_denomination,
        case
          when p_fallback_instrument in ('note', 'coin') then p_fallback_instrument
          when p_fallback_denomination in (1, 5, 10) then 'coin'
          else 'note'
        end,
        1
      );
    end if;
  end;
  $$;

  revoke all on function private.clip_text(text, integer) from public, anon, authenticated;
  revoke all on function private.safe_photo_url(text) from public, anon, authenticated;
  revoke all on function private.replace_counterfeit_items(uuid, jsonb, integer, text) from public, anon, authenticated;

  -- Mobile intake. p_suspected_reason is only a fallback for the narrative.
  drop function if exists public.submit_counterfeit_report(text, integer, text, text, boolean, text);
  drop function if exists public.submit_counterfeit_report(
    text, integer, text, text, boolean, text, text, text, text, text, text, text, text, text, jsonb, text
  );

  -- p_client_ref makes retries idempotent: a replay returns the existing case.
  create or replace function public.submit_counterfeit_report(
    p_case_number text,
    p_denomination integer,
    p_barangay text,
    p_suspected_reason text,
    p_is_anonymous boolean default true,
    p_status text default 'Pending',
    p_venue_type text default null,
    p_source_location text default null,
    p_incident_when text default null,
    p_bill_photo_url text default null,
    p_vision_type text default null,
    p_reporter_name text default null,
    p_contact_phone text default null,
    p_instrument_type text default null,
    p_items_json jsonb default null,
    p_narrative text default null,
    p_client_ref uuid default null
  )
  returns table (id uuid, case_number text)
  language plpgsql
  security definer
  set search_path = ''
  set row_security = off
  as $$
  #variable_conflict use_column
  declare
    v_case text := trim(coalesce(p_case_number, ''));
    v_barangay text := trim(coalesce(p_barangay, ''));
    v_status text := coalesce(nullif(trim(coalesce(p_status, '')), ''), 'Pending');
    v_anonymous boolean := coalesce(p_is_anonymous, true);
    v_narrative text := coalesce(
      private.clip_text(p_narrative, 2000),
      private.clip_text(
        regexp_replace(regexp_replace(coalesce(p_suspected_reason, ''), '\[[^\]]*\]', '', 'g'), 'Narrative:\s*', '', 'i'),
        2000
      )
    );
    v_photo text := private.safe_photo_url(p_bill_photo_url);
    v_recent int;
    v_id uuid;
    v_existing_case text;
  begin
    -- Replayed submission: return the existing case before the rate limits.
    if p_client_ref is not null then
      select r.id, r.case_number into v_id, v_existing_case
      from public.counterfeit_reports r
      where r.client_ref = p_client_ref;
      if v_id is not null then
        return query select v_id, v_existing_case;
        return;
      end if;
    end if;

    if char_length(v_case) not between 8 and 40 then
      raise exception 'invalid case_number';
    end if;
    if p_denomination is null or not (p_denomination = any (array[1, 5, 10, 20, 50, 100, 200, 500, 1000])) then
      raise exception 'invalid denomination';
    end if;
    if char_length(v_barangay) not between 2 and 80 then
      raise exception 'invalid barangay';
    end if;
    if v_narrative is null or char_length(v_narrative) < 3 then
      raise exception 'invalid narrative';
    end if;
    if v_status <> 'Pending' then
      raise exception 'invalid status';
    end if;

    select count(*)::int into v_recent
    from public.counterfeit_reports r
    where r.barangay = v_barangay
      and r.created_at > now() - interval '15 minutes';
    if v_recent >= 5 then
      raise exception 'rate limit exceeded';
    end if;

    select count(*)::int into v_recent
    from public.counterfeit_reports r
    where r.created_at > now() - interval '1 hour';
    if v_recent >= 30 then
      raise exception 'rate limit exceeded';
    end if;

    begin
      insert into public.counterfeit_reports as r (
        case_number, barangay, narrative, is_anonymous, status,
        venue_type, source_location, incident_when, vision_type,
        reporter_name, contact_phone, client_ref
      )
      values (
        v_case,
        v_barangay,
        v_narrative,
        v_anonymous,
        v_status,
        private.clip_text(p_venue_type, 80),
        private.clip_text(p_source_location, 120),
        private.clip_text(p_incident_when, 80),
        private.clip_text(p_vision_type, 80),
        case when v_anonymous then null else private.clip_text(p_reporter_name, 80) end,
        case when v_anonymous then null else private.clip_text(p_contact_phone, 32) end,
        p_client_ref
      )
      returning r.id into v_id;
    exception when unique_violation then
      -- Concurrent retries of one report: return the winner. Otherwise it is
      -- a real case_number collision and the phone retries with a new number.
      if p_client_ref is not null then
        select r.id, r.case_number into v_id, v_existing_case
        from public.counterfeit_reports r
        where r.client_ref = p_client_ref;
        if v_id is not null then
          return query select v_id, v_existing_case;
          return;
        end if;
      end if;
      raise;
    end;

    perform private.replace_counterfeit_items(v_id, p_items_json, p_denomination, p_instrument_type);

    if v_photo is not null then
      insert into public.case_photos (counterfeit_report_id, uploaded_by, photo_url)
      values (v_id, null, v_photo);
    end if;

    return query select v_id, v_case;
  end;
  $$;

  revoke all on function public.submit_counterfeit_report(
    text, integer, text, text, boolean, text, text, text, text, text, text, text, text, text, jsonb, text, uuid
  ) from public;
  grant execute on function public.submit_counterfeit_report(
    text, integer, text, text, boolean, text, text, text, text, text, text, text, text, text, jsonb, text, uuid
  ) to anon, authenticated;

  drop function if exists public.correct_counterfeit_report(text, integer, text, text, boolean);

  create or replace function public.correct_counterfeit_report(
    p_case_number text,
    p_denomination integer,
    p_barangay text,
    p_suspected_reason text,
    p_is_anonymous boolean default true,
    p_venue_type text default null,
    p_source_location text default null,
    p_incident_when text default null,
    p_bill_photo_url text default null,
    p_vision_type text default null,
    p_reporter_name text default null,
    p_contact_phone text default null,
    p_instrument_type text default null,
    p_items_json jsonb default null,
    p_narrative text default null
  )
  returns table (id uuid)
  language plpgsql
  security definer
  set search_path = ''
  set row_security = off
  as $$
  declare
    v_case text := trim(coalesce(p_case_number, ''));
    v_barangay text := trim(coalesce(p_barangay, ''));
    v_narrative text := coalesce(
      private.clip_text(p_narrative, 2000),
      private.clip_text(
        regexp_replace(regexp_replace(coalesce(p_suspected_reason, ''), '\[[^\]]*\]', '', 'g'), 'Narrative:\s*', '', 'i'),
        2000
      )
    );
    v_photo text := private.safe_photo_url(p_bill_photo_url);
    v_id uuid;
  begin
    if char_length(v_case) not between 8 and 40 then
      raise exception 'invalid case_number';
    end if;
    if p_denomination is null or not (p_denomination = any (array[1, 5, 10, 20, 50, 100, 200, 500, 1000])) then
      raise exception 'invalid denomination';
    end if;
    if char_length(v_barangay) not between 2 and 80 then
      raise exception 'invalid barangay';
    end if;
    if v_narrative is null or char_length(v_narrative) < 3 then
      raise exception 'invalid narrative';
    end if;

    update public.counterfeit_reports r
    set
      barangay = v_barangay,
      narrative = v_narrative,
      is_anonymous = coalesce(p_is_anonymous, r.is_anonymous),
      venue_type = coalesce(private.clip_text(p_venue_type, 80), r.venue_type),
      source_location = coalesce(private.clip_text(p_source_location, 120), r.source_location),
      incident_when = coalesce(private.clip_text(p_incident_when, 80), r.incident_when),
      vision_type = coalesce(private.clip_text(p_vision_type, 80), r.vision_type),
      reporter_name = case
        when coalesce(p_is_anonymous, r.is_anonymous) then null
        else coalesce(private.clip_text(p_reporter_name, 80), r.reporter_name)
      end,
      contact_phone = case
        when coalesce(p_is_anonymous, r.is_anonymous) then null
        else coalesce(private.clip_text(p_contact_phone, 32), r.contact_phone)
      end,
      reporter_updated_at = now()
    where r.case_number = v_case
      and r.status = 'Pending'
      and r.created_at > now() - interval '24 hours'
    returning r.id into v_id;

    if v_id is null then
      raise exception 'case not found';
    end if;

    perform private.replace_counterfeit_items(v_id, p_items_json, p_denomination, p_instrument_type);

    if v_photo is not null then
      delete from public.case_photos
      where counterfeit_report_id = v_id and uploaded_by is null;
      insert into public.case_photos (counterfeit_report_id, uploaded_by, photo_url)
      values (v_id, null, v_photo);
    end if;

    return query select v_id;
  end;
  $$;

  revoke all on function public.correct_counterfeit_report(
    text, integer, text, text, boolean, text, text, text, text, text, text, text, text, jsonb, text
  ) from public;
  grant execute on function public.correct_counterfeit_report(
    text, integer, text, text, boolean, text, text, text, text, text, text, text, text, jsonb, text
  ) to anon, authenticated;

  alter table public.counterfeit_reports enable row level security;
  alter table public.counterfeit_reports no force row level security;

  drop policy if exists "Admins can view counterfeit reports" on public.counterfeit_reports;
  create policy "Admins can view counterfeit reports"
  on public.counterfeit_reports
  for select
  to authenticated
  using (
    exists (
      select 1
      from public.admin_users
      where admin_users.user_id = (select auth.uid())
    )
  );

  drop policy if exists "Admins can update counterfeit reports" on public.counterfeit_reports;
  create policy "Admins can update counterfeit reports"
  on public.counterfeit_reports
  for update
  to authenticated
  using (
    exists (
      select 1
      from public.admin_users
      where admin_users.user_id = (select auth.uid())
    )
  )
  with check (
    exists (
      select 1
      from public.admin_users
      where admin_users.user_id = (select auth.uid())
    )
  );

  revoke all on table public.counterfeit_reports from anon;
  revoke all on table public.counterfeit_reports from authenticated;
  grant select, update on table public.counterfeit_reports to authenticated;

  -- Items come only from the intake functions; admins add notes and photos.
  alter table public.counterfeit_items enable row level security;
  alter table public.case_notes enable row level security;
  alter table public.case_photos enable row level security;

  revoke all on table public.counterfeit_items, public.case_notes, public.case_photos from anon, authenticated;
  grant select on table public.counterfeit_items to authenticated;
  grant select, insert on table public.case_notes to authenticated;
  grant select, insert, delete on table public.case_photos to authenticated;

  drop policy if exists "Admins can view counterfeit items" on public.counterfeit_items;
  create policy "Admins can view counterfeit items"
  on public.counterfeit_items for select to authenticated
  using (exists (select 1 from public.admin_users a where a.user_id = (select auth.uid())));

  drop policy if exists "Admins can view case notes" on public.case_notes;
  create policy "Admins can view case notes"
  on public.case_notes for select to authenticated
  using (exists (select 1 from public.admin_users a where a.user_id = (select auth.uid())));

  drop policy if exists "Admins can add case notes" on public.case_notes;
  create policy "Admins can add case notes"
  on public.case_notes for insert to authenticated
  with check (
    admin_id = (select auth.uid())
    and exists (select 1 from public.admin_users a where a.user_id = (select auth.uid()))
  );

  drop policy if exists "Admins can view case photos" on public.case_photos;
  create policy "Admins can view case photos"
  on public.case_photos for select to authenticated
  using (exists (select 1 from public.admin_users a where a.user_id = (select auth.uid())));

  drop policy if exists "Admins can add case photos" on public.case_photos;
  create policy "Admins can add case photos"
  on public.case_photos for insert to authenticated
  with check (
    uploaded_by = (select auth.uid())
    and exists (select 1 from public.admin_users a where a.user_id = (select auth.uid()))
  );

  drop policy if exists "Admins can remove case photos" on public.case_photos;
  create policy "Admins can remove case photos"
  on public.case_photos for delete to authenticated
  using (exists (select 1 from public.admin_users a where a.user_id = (select auth.uid())));

  -- New Supabase projects do not grant Data API access automatically.
  -- RLS still decides which rows a signed-in admin can see.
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
