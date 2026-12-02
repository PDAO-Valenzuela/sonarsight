# SonarSight

Android app and PDAO admin website for Valenzuela. The database for this copy is the Supabase project **PDAO-Valenzuela's SonarSight**.

## What is here

- `sonarsight_app` — Flutter Android app
- `sonarsight_web` — admin website
- `supabase` — table structure, row security, Edge Functions, and the password-reset email

The database on Supabase is already created and empty except for the first admin account. Do not run the SQL files again on that project.

## Keys

Local `.env` and `dart_defines.json` files point at the PDAO Supabase project. They contain the publishable key only. They do not contain a Groq key or a service-role key.

Set these in the Supabase dashboard under **Edge Functions → Secrets** before deploying functions:

- `GROQ_API_KEY` — the client's own Groq key, for wallet voice help
- `GOOGLE_NL_API_KEY` — optional. The admin site already labels feedback with its own word list when this is empty.

Deploy `supabase/functions/groq-proxy` and `supabase/functions/analyze-sentiment` from this folder after the secrets exist.

## Camera testing mode

The testing tools stay in the app and stay off in a normal build. A later developer turns them on with:

```powershell
flutter build apk --release --dart-define-from-file=sonarsight_app/dart_defines.json --dart-define=CAMERA_TEST_MODE=true
```

## App downloads

The website does not point at a Google Drive folder. When PDAO has a folder for the APK, set `VITE_APK_DOWNLOAD_URL` and `VITE_APK_VIEW_URL` in the web environment.

## Website hosting

On Vercel, set `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY` to the same values as `sonarsight_web/.env`. Then add the live site URL under Supabase **Authentication → URL Configuration** so password-reset email links return to the admin site.
