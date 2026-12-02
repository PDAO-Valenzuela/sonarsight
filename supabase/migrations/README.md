# Schema updates

These files were applied on the PDAO Supabase project after `schema.sql`.

Run them only on a new empty database, after `schema.sql`, and in this order:

1. `20261012_admin_password_reset_email_check.sql`
2. `20261012_admin_profiles_own_row_only.sql`

Then run `../storage_report_evidence.sql` to create the report photo bucket.
