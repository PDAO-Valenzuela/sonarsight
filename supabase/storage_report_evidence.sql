-- Photo bucket for counterfeit report images.
-- Run once after schema.sql on a new Supabase project.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'report-evidence',
  'report-evidence',
  true,
  2097152,
  array['image/jpeg', 'image/jpg', 'image/png']
)
on conflict (id) do update
set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Public can read report evidence" on storage.objects;
create policy "Public can read report evidence"
on storage.objects
for select
to anon, authenticated
using (bucket_id = 'report-evidence');

drop policy if exists "Anyone can upload report evidence" on storage.objects;
create policy "Anyone can upload report evidence"
on storage.objects
for insert
to anon, authenticated
with check (
  bucket_id = 'report-evidence'
  and name like 'counterfeit/%'
);
