-- Paste this whole file in the Supabase SQL editor (one run).
-- 1. Links reports and activity logs to admins.
-- 2. Normalizes counterfeit_reports: items, case notes and photos move to
--    their own tables; duplicate columns are removed.
-- 3. Restores updated_at triggers, removes unused columns / app_release,
--    and closes the open counterfeit_reports policies.
-- Afterwards delete the empty "app-releases" bucket in Dashboard > Storage
-- (Supabase blocks deleting buckets from SQL).

begin;

-- ---------------------------------------------------------------------------
-- Admin chain: auth.users -> admin_users -> admin_profiles / activity_logs
-- ---------------------------------------------------------------------------
alter table public.admin_profiles drop constraint if exists admin_profiles_user_id_fkey;
alter table public.admin_profiles
  add constraint admin_profiles_user_id_fkey
  foreign key (user_id) references public.admin_users(user_id) on delete cascade;

alter table public.activity_logs drop constraint if exists activity_logs_admin_id_fkey;
alter table public.activity_logs
  add constraint activity_logs_admin_id_fkey
  foreign key (admin_id) references public.admin_users(user_id) on delete set null;

-- ---------------------------------------------------------------------------
-- Feedback reports: who reviewed them; drop the unused location column
-- ---------------------------------------------------------------------------
alter table public.user_reports
  add column if not exists reviewed_by uuid
    references public.admin_users(user_id) on delete set null;
alter table public.user_reports drop column if exists location;

create index if not exists idx_user_reports_reviewed_by
  on public.user_reports (reviewed_by);

-- ---------------------------------------------------------------------------
-- Counterfeit reports: case columns the admin site saves
-- ---------------------------------------------------------------------------
alter table public.counterfeit_reports
  add column if not exists finding text,
  add column if not exists field_assessment text,
  add column if not exists transmittal_slip text,
  add column if not exists status_updated_at timestamptz,
  add column if not exists reporter_updated_at timestamptz,
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists handled_by uuid
    references public.admin_users(user_id) on delete set null;

create index if not exists idx_counterfeit_reports_handled_by
  on public.counterfeit_reports (handled_by);

-- ---------------------------------------------------------------------------
-- New child tables (one case has many items / notes / photos)
-- ---------------------------------------------------------------------------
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

create index if not exists idx_counterfeit_items_report_id
  on public.counterfeit_items (counterfeit_report_id);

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

create index if not exists idx_case_notes_report_id
  on public.case_notes (counterfeit_report_id, created_at);
create index if not exists idx_case_notes_admin_id
  on public.case_notes (admin_id);

create table if not exists public.case_photos (
  id uuid primary key default gen_random_uuid(),
  counterfeit_report_id uuid not null
    references public.counterfeit_reports(id) on delete cascade,
  uploaded_by uuid default auth.uid()
    references public.admin_users(user_id) on delete set null,
  photo_url text not null check (char_length(photo_url) > 0),
  created_at timestamptz not null default now()
);

create index if not exists idx_case_photos_report_id
  on public.case_photos (counterfeit_report_id, created_at);
create index if not exists idx_case_photos_uploaded_by
  on public.case_photos (uploaded_by);

-- ---------------------------------------------------------------------------
-- Move existing data into the new tables
-- ---------------------------------------------------------------------------
-- Intake data from the old single-table layout (skipped once those columns are gone)
do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'counterfeit_reports'
      and column_name = 'items_json'
  ) then
    execute $sql$
      insert into public.counterfeit_items (counterfeit_report_id, denomination, instrument_type, quantity, created_at)
      select
        c.id,
        (e->>'denomination')::int,
        case when e->>'instrument_type' = 'coin' then 'coin' else 'note' end,
        least(99, greatest(1, coalesce(nullif(e->>'quantity', '')::int, 1))),
        c.created_at
      from public.counterfeit_reports c
      cross join lateral jsonb_array_elements(
        case when jsonb_typeof(c.items_json) = 'array' then c.items_json else '[]'::jsonb end
      ) as e
      where (e->>'denomination') ~ '^[0-9]+$'
        and (e->>'denomination')::int in (1, 5, 10, 20, 50, 100, 200, 500, 1000)
        and not exists (select 1 from public.counterfeit_items i where i.counterfeit_report_id = c.id)
    $sql$;
    execute $sql$
      insert into public.counterfeit_items (counterfeit_report_id, denomination, instrument_type, quantity, created_at)
      select
        c.id,
        c.denomination::int,
        case when c.instrument_type = 'coin' then 'coin' else 'note' end,
        1,
        c.created_at
      from public.counterfeit_reports c
      where c.denomination::text ~ '^[0-9]+$'
        and c.denomination::int in (1, 5, 10, 20, 50, 100, 200, 500, 1000)
        and not exists (select 1 from public.counterfeit_items i where i.counterfeit_report_id = c.id)
    $sql$;
    execute $sql$
      insert into public.case_photos (counterfeit_report_id, uploaded_by, photo_url, created_at)
      select c.id, null, trim(c.bill_photo_url), c.created_at
      from public.counterfeit_reports c
      where nullif(trim(c.bill_photo_url), '') is not null
        and not exists (select 1 from public.case_photos p where p.counterfeit_report_id = c.id)
    $sql$;
    execute $sql$
      update public.counterfeit_reports
      set narrative = coalesce(
        nullif(trim(narrative), ''),
        nullif(trim(regexp_replace(regexp_replace(suspected_reason, '\[[^\]]*\]', '', 'g'), 'Narrative:\s*', '', 'i')), ''),
        'No description provided.'
      )
      where narrative is null or trim(narrative) = ''
    $sql$;
  end if;
end;
$$;

-- Case files saved by the older admin site as JSON in investigation_findings
do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'counterfeit_reports'
      and column_name = 'investigation_findings'
  ) then
    execute $sql$
      with docket as (
        select c.id, c.created_at, c.investigation_findings::jsonb as j
        from public.counterfeit_reports c
        where c.investigation_findings ~ '^\s*\{'
      ),
      assessment as (
        update public.counterfeit_reports r
        set field_assessment = coalesce(r.field_assessment, nullif(trim(d.j->>'assessment'), '')),
            finding = coalesce(r.finding, nullif(trim(d.j->>'finding'), ''))
        from docket d
        where d.id = r.id
        returning r.id
      ),
      notes as (
        insert into public.case_notes (counterfeit_report_id, admin_id, entry_type, label, body, created_at)
        select d.id, null, 'note', null, left(n->>'text', 2000),
               coalesce((n->>'created_at')::timestamptz, d.created_at)
        from docket d
        cross join lateral jsonb_array_elements(coalesce(d.j->'notes', '[]'::jsonb)) n
        where nullif(trim(n->>'text'), '') is not null
        returning id
      ),
      timeline as (
        insert into public.case_notes (counterfeit_report_id, admin_id, entry_type, label, body, created_at)
        select d.id, null, 'timeline', left(coalesce(t->>'label', 'Update'), 80),
               left(coalesce(nullif(t->>'detail', ''), t->>'label', 'Update'), 2000),
               coalesce((t->>'at')::timestamptz, d.created_at)
        from docket d
        cross join lateral jsonb_array_elements(coalesce(d.j->'timeline', '[]'::jsonb)) t
        returning id
      )
      insert into public.case_photos (counterfeit_report_id, uploaded_by, photo_url, created_at)
      select d.id, null, p->>'url', d.created_at
      from docket d
      cross join lateral jsonb_array_elements(coalesce(d.j->'photos', '[]'::jsonb)) p
      where nullif(p->>'url', '') is not null
        and not exists (
          select 1 from public.case_photos x
          where x.counterfeit_report_id = d.id and x.photo_url = p->>'url'
        )
    $sql$;
  end if;
end;
$$;


-- ---------------------------------------------------------------------------
-- Drop duplicate and unused counterfeit columns
-- ---------------------------------------------------------------------------
alter table public.counterfeit_reports
  drop column if exists denomination,
  drop column if exists instrument_type,
  drop column if exists items_json,
  drop column if exists suspected_reason,
  drop column if exists bill_photo_url,
  drop column if exists contact_number,
  drop column if exists pdao_id,
  drop column if exists venue_category,
  drop column if exists officer_notes,
  drop column if exists bsp_receipt_no,
  drop column if exists bill_image_url,
  drop column if exists investigation_findings,
  drop column if exists attachment_name;

alter table public.counterfeit_reports
  alter column narrative set not null,
  alter column status set default 'Pending',
  alter column is_anonymous set default true,
  alter column reporter_name drop default,
  alter column barangay drop default,
  alter column created_at set default now();

alter table public.counterfeit_reports
  drop constraint if exists counterfeit_reports_status_check;
alter table public.counterfeit_reports
  add constraint counterfeit_reports_status_check
    check (status in ('Pending', 'In Review', 'Closed'));

-- ---------------------------------------------------------------------------
-- Activity logs point at the report they were about
-- ---------------------------------------------------------------------------
alter table public.activity_logs
  add column if not exists user_report_id uuid
    references public.user_reports(id) on delete set null,
  add column if not exists counterfeit_report_id uuid
    references public.counterfeit_reports(id) on delete set null;

create index if not exists idx_activity_logs_user_report_id
  on public.activity_logs (user_report_id);
create index if not exists idx_activity_logs_counterfeit_report_id
  on public.activity_logs (counterfeit_report_id);

-- ---------------------------------------------------------------------------
-- Private helpers for the mobile intake functions (not callable via the API)
-- ---------------------------------------------------------------------------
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

-- ---------------------------------------------------------------------------
-- Mobile intake functions. Same inputs as before so installed APKs keep
-- working; p_suspected_reason is only a fallback for the narrative now.
-- ---------------------------------------------------------------------------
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
  if v_status <> 'Pending' then
    raise exception 'invalid status';
  end if;

  select count(*)::int into v_recent
  from public.counterfeit_reports
  where barangay = v_barangay
    and created_at > now() - interval '15 minutes';
  if v_recent >= 5 then
    raise exception 'rate limit exceeded';
  end if;

  select count(*)::int into v_recent
  from public.counterfeit_reports
  where created_at > now() - interval '1 hour';
  if v_recent >= 30 then
    raise exception 'rate limit exceeded';
  end if;

  insert into public.counterfeit_reports as r (
    case_number, barangay, narrative, is_anonymous, status,
    venue_type, source_location, incident_when, vision_type,
    reporter_name, contact_phone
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
    case when v_anonymous then null else private.clip_text(p_contact_phone, 32) end
  )
  returning r.id into v_id;

  perform private.replace_counterfeit_items(v_id, p_items_json, p_denomination, p_instrument_type);

  if v_photo is not null then
    insert into public.case_photos (counterfeit_report_id, uploaded_by, photo_url)
    values (v_id, null, v_photo);
  end if;

  return query select v_id;
end;
$$;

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

revoke all on function public.submit_counterfeit_report(
  text, integer, text, text, boolean, text, text, text, text, text, text, text, text, text, jsonb, text
) from public;
grant execute on function public.submit_counterfeit_report(
  text, integer, text, text, boolean, text, text, text, text, text, text, text, text, text, jsonb, text
) to anon, authenticated;

revoke all on function public.correct_counterfeit_report(
  text, integer, text, text, boolean, text, text, text, text, text, text, text, text, jsonb, text
) from public;
grant execute on function public.correct_counterfeit_report(
  text, integer, text, text, boolean, text, text, text, text, text, text, text, text, jsonb, text
) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Triggers: updated_at, plus who handled / reviewed a report
-- ---------------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create or replace function public.stamp_counterfeit_handling()
returns trigger
language plpgsql
set search_path = ''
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

create or replace function public.stamp_user_report_review()
returns trigger
language plpgsql
set search_path = ''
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

drop trigger if exists trg_user_reports_updated_at on public.user_reports;
create trigger trg_user_reports_updated_at
before update on public.user_reports
for each row execute function public.set_updated_at();

drop trigger if exists trg_user_reports_reviewed_by on public.user_reports;
create trigger trg_user_reports_reviewed_by
before update on public.user_reports
for each row execute function public.stamp_user_report_review();

drop trigger if exists trg_admin_profiles_updated_at on public.admin_profiles;
create trigger trg_admin_profiles_updated_at
before update on public.admin_profiles
for each row execute function public.set_updated_at();

drop trigger if exists trg_counterfeit_reports_updated_at on public.counterfeit_reports;
create trigger trg_counterfeit_reports_updated_at
before update on public.counterfeit_reports
for each row execute function public.set_updated_at();

drop trigger if exists trg_counterfeit_reports_handling on public.counterfeit_reports;
create trigger trg_counterfeit_reports_handling
before update on public.counterfeit_reports
for each row execute function public.stamp_counterfeit_handling();

-- ---------------------------------------------------------------------------
-- Row level security
-- ---------------------------------------------------------------------------
drop policy if exists "Allow anon insert counterfeit reports" on public.counterfeit_reports;
drop policy if exists "Allow counterfeit report intake" on public.counterfeit_reports;
drop policy if exists "Allow read counterfeit reports" on public.counterfeit_reports;
drop policy if exists "Allow update counterfeit reports" on public.counterfeit_reports;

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

-- ---------------------------------------------------------------------------
-- Unused APK release table and its storage policies
-- ---------------------------------------------------------------------------
drop policy if exists "Admins can delete app releases" on storage.objects;
drop policy if exists "Admins can replace app releases" on storage.objects;
drop policy if exists "Admins can upload app releases" on storage.objects;
drop policy if exists "Public can download app releases" on storage.objects;
drop table if exists public.app_release;
drop function if exists public.touch_app_release_updated_at();

commit;

notify pgrst, 'reload schema';
