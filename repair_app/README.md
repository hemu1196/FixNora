# FixNora Phase 01

The Android app uses Supabase Auth, Postgres, private Storage, and Realtime. It does not require the local FastAPI/SQLite demo server. The earlier booking demo is retained at `legacy/main.dart` for reference while this foundation is wired to the hosted database.

## Configure a cloud build

Copy `config/demo.example.json` to `config/demo.json`, then set its Supabase project URL and client-safe anon/publishable key. `config/demo.json` is excluded from Git. Never put a service-role key or database password in a Flutter define or app file.

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define-from-file=config/demo.json
```

The Supabase project uses the Mumbai region when available. Apply the ordered SQL files under `../supabase/migrations`, deploy `../supabase/functions/validate-upload`, configure the Android callback `in.fixnora.demo://auth-callback`, and keep email confirmation enabled. Supabase's built-in SMTP is limited to 2 emails per hour; use a provider's free SMTP tier only if available and authorized on the account. Without SMTP, confirmation and recovery email delivery is not verified.

## Demo accounts

After applying migrations, run `../scripts/seed_demo.py` from the repository root with `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` in the shell environment. It creates synthetic accounts and records, never deletes existing users, and writes random credentials to ignored `demo-credentials.json` with owner-only permissions. Do not commit or share that file. The service-role key is used only by the provisioning script.

`../scripts/test_cloud.py` exercises real email/password sessions and RLS using `SUPABASE_ANON_KEY` and the private credentials file. It retains synthetic cloud records so persistence can be checked.
