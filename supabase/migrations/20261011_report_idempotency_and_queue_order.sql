-- Idempotent mobile intake + triage-queue indexes.
--
-- 1. counterfeit_reports.client_ref: a UUID the phone generates once per
--    report and re-sends on every retry. A retry whose first attempt already
--    reached the server returns the existing row instead of inserting a
--    second case.
-- 2. submit_counterfeit_report gains p_client_ref and now returns the stored
--    case_number, so the phone learns the real case number even when the
--    original response was lost. Older APKs keep working: p_client_ref
--    defaults to null and the extra output column is ignored.
-- 3. Indexes for the admin queue: FIFO pending triage (status, created_at
--    scanned ascending) and the newest-first feeds (created_at desc). A btree
--    is read in either direction. Both are declared in schema.sql but were
--    missing from the hosted database.

alter table public.counterfeit_reports
  add column if not exists client_ref uuid;

create unique index if not exists counterfeit_reports_client_ref_key
  on public.counterfeit_reports (client_ref)
  where client_ref is not null;

create index if not exists idx_counterfeit_reports_created_at
  on public.counterfeit_reports (created_at desc);
create index if not exists idx_counterfeit_reports_status_created_at
  on public.counterfeit_reports (status, created_at desc);

-- Return type changes (adds case_number), so the old function must be dropped.
drop function if exists public.submit_counterfeit_report(
  text, integer, text, text, boolean, text, text, text, text, text, text, text, text, text, jsonb, text
);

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
  -- Replayed submission: hand back the case that already exists. Checked
  -- before the rate limits so a retry never counts against them.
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
    -- Two retries of the same report raced: return the one that won.
    -- Otherwise it is a genuine case_number collision; re-raise so the
    -- phone picks a new case number (keeping the same client_ref).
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
