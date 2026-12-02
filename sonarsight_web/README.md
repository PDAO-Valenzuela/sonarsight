# sonarsight_web

PDAO admin portal for SonarSight: login, dashboard KPIs, counterfeit case workflow, user feedback, activity logs, and CSV/PDF export.

## Getting started

1. Copy `.env.example` to `.env` if you have one, or set Vite env vars:
   - `VITE_SUPABASE_URL`
   - `VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY`
   - `VITE_PDAO_OFFICE_CODE` (optional; defaults to `PDAO-VAL-01`)
2. `npm install`
3. `npm run dev`

## Notes

- Only rows in `admin_users` can use the console. Other Auth users are signed out.
- Sessions idle out after 15 minutes (warning at 13 minutes).
- Counterfeit intake from the mobile app is stored in `counterfeit_reports` via `submit_counterfeit_report`.
- This is a supervised PDAO triage tool, not a public website.
