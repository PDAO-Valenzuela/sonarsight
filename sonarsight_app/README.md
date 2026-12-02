# SonarSight mobile app

Flutter Android app for bill and coin scanning, a wallet, and voice guidance. The admin site is in `sonarsight_web`.

## Setup

1. Install Flutter (stable) and the Android SDK.
2. Copy `.env.example` to `.env` for debug runs.
3. Copy `dart_defines.json.example` to `dart_defines.json` for release APKs.
4. Fill both files with the PDAO Supabase URL and publishable key. Leave `GROQ_API_KEY` empty unless this device should call Groq directly. The preferred path is the `groq-proxy` Edge Function.

```powershell
flutter pub get
flutter run
.\tool\build_release_apk.ps1
```

The release APK is `build\app\outputs\flutter-apk\app-release.apk`.

## Camera testing mode

Production builds keep the camera clean. Testing mode adds the model picker, confidence boxes, filters, and the scan log. It is off unless the build passes this flag:

```powershell
flutter build apk --release --dart-define-from-file=dart_defines.json --dart-define=CAMERA_TEST_MODE=true
```

The older bills model (`best_billver2.tflite`) is included only for that A/B compare.
