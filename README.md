# Geofence Registration (Flutter)

This is a separate Flutter app based on the supplied geofence registration screen. It stores verified registrations in Supabase Postgres and has a **Saved** page with the full saved details.

## Supabase setup

1. Create or choose a Supabase project for this app.
2. In **Authentication → Sign In / Providers**, enable **Allow anonymous sign-ins**. Anonymous sessions persist on the device; records are scoped to that account by Row Level Security.
3. Apply [`supabase/migrations/20261203000000_create_registrations.sql`](supabase/migrations/20261203000000_create_registrations.sql) in the project's SQL Editor. The attempt to apply it through the connected Supabase tools failed while the database connection was rejecting credentials, so the table is not confirmed as present yet.
4. Copy the Project URL and **publishable** key from the project's Connect dialog. Do not use a `service_role` or secret key in the app.

This app is configured for the Supabase project supplied for this app in `codemagic.yaml`. The publishable key is intended for client use; never put a service-role or secret key in a mobile app. The connected Supabase account cannot currently access this project, so the SQL migration still needs to be run in that project's SQL Editor and Anonymous Sign-Ins enabled before the app can save data.

## Install and run

Requires Flutter with Android support and Android SDK/Java installed.

```powershell
cd geofence_registration
# Generate only the Android platform scaffold so Flutter does not replace lib/main.dart.
flutter create --project-name geofence_registration --platforms android .flutter_scaffold
Copy-Item -Recurse .flutter_scaffold\android .\android
Copy-Item .flutter_scaffold\.metadata .\.metadata
Remove-Item -Recurse -Force .flutter_scaffold
flutter pub get
flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_YOUR_KEY
```

This generates the Android Gradle wrapper and platform files for the installed Flutter version without replacing the app source.

Build an installable APK:

```powershell
flutter build apk --release --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_YOUR_KEY
```

The APK will be at `build/app/outputs/flutter-apk/app-release.apk`.

## Build on Codemagic

This folder is a standalone Git repository root. Push it to GitHub, connect that repository in Codemagic, and start the **Android APK** workflow. `codemagic.yaml` creates the Android platform scaffold on the cloud worker and builds an installable debug APK, which appears under build artifacts. For store distribution or a release APK, configure Android signing in Codemagic and switch the workflow to `--release`.

## App behavior

- The map only draws geofence corners; there is no user-location picker or map pin.
- To preserve the existing database schema, saved rows receive `0, 0` for the required latitude and longitude columns. The Saved page does not display these placeholder values.
- **Saved** shows records belonging to this device's anonymous Supabase account. An anonymous account cannot be recovered after app data is cleared or the app is reinstalled. Add a permanent sign-in method before using this for records that must follow a person across devices.
- The map is a simple interactive geofence canvas with the original sample Hyderabad bounds; it is not a live street map or GPS location provider.
