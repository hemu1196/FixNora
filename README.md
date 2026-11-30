# FixNora

FixNora connects Indian customers with local repair technicians and businesses. The Phase 01 Android foundation uses Supabase for hosted authentication, PostgreSQL, private uploads, and Realtime. It does not need the local FastAPI/SQLite server.

## Android app

The active Flutter package is [`repair_app`](repair_app/README.md). Configure a local client-safe Supabase URL and anon/publishable key in `repair_app/config/demo.json`, then build with:

```sh
cd repair_app
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define-from-file=config/demo.json
```

Never put a service-role key or database password in the app. Apply the ordered SQL migrations in `supabase/migrations`, deploy `supabase/functions/validate-upload`, and provision synthetic demo accounts with `scripts/seed_demo.py` after setting server-side credentials in your shell.

## Existing local demo

`start.command`, `backend/`, `compose.yaml`, and `repair_app/legacy/main.dart` preserve the earlier local web/SQLite workflow and repair booking implementation. That local service is useful for reference; the Phase 01 Android build uses Supabase.

See [`PHASE01_IMPLEMENTATION.md`](PHASE01_IMPLEMENTATION.md) for implemented work, verification results, free-tier limits, and remaining hosted setup.
