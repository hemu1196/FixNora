# FixNora — Doorstep Repair & Service Marketplace *(Work in Progress)*

A Flutter and Supabase repair marketplace connecting customers with local technicians and service businesses, paired with a legacy FastAPI/SQLite reference backend.

**Links:** [Source Code](https://github.com/hemu1196/FixNora) · [Phase 01 Implementation Notes](PHASE01_IMPLEMENTATION.md) · [Active Flutter Package](repair_app/README.md)

---

## Overview

FixNora models a three-role repair marketplace (Customer, Technician/Business, Admin) with service discovery, technician onboarding and approval, bookings, estimates, simulated demo payments, invoices, messaging, and device passports. The repository is currently **in active development** — the local Flutter code and Supabase SQL migrations are built, while hosted cloud project provisioning and the Android release APK remain pending.

## Current Status

**Implemented (Local / Code Complete)**
- Ordered Supabase SQL migrations (`supabase/migrations/`) covering profiles, roles, businesses, technician approvals, service catalog, bookings, estimates, demo payments, invoices, reviews, support tickets, and audit records.
- Row-Level Security (RLS) policies and permission-checking PostgreSQL RPC functions.
- Upload validation Edge Function (`supabase/functions/validate-upload`).
- Active Flutter application in [`repair_app/`](repair_app/README.md) with Supabase Auth session restoration, secure token storage, role dashboards, booking creation, estimate approval, demo payments, invoice PDF preview, and device records.
- Legacy reference backend in `backend/` (FastAPI + SQLite) with `backend/tests/test_flow.py` (6 pytest functions).

**Pending / Not Yet Deployed**
- Hosted Supabase project creation, migration deployment, and authenticated cloud end-to-end verification.
- Public web deployment (the previous `fixnora-web.vercel.app` link returned HTTP `404` during the December 2026 audit and has been removed).
- Release Android APK build.

## Technology Stack

| Layer | Technology | Purpose |
|---|---|---|
| Mobile Client | Flutter, Dart | Role-based Android/cross-platform UI (`repair_app/`) |
| Backend / Cloud (Active Target) | Supabase (Auth, PostgreSQL, RLS, Storage, Edge Functions, Realtime) | Hosted auth, schema, uploads, and RPC workflows |
| Legacy Reference Backend | FastAPI, SQLite (`backend/`) | Earlier local demo server preserved for reference |

## Screenshot

*No live application screenshot committed yet. Recommended captures once Supabase is provisioned: customer service discovery, booking/estimate workflow, and technician dashboard.*

## Getting Started

### Active Flutter Package (`repair_app/`)
Provide your own client-safe Supabase URL and anon/publishable key in `repair_app/config/demo.json` (never place a service-role key or database password in the Flutter client):

```bash
git clone https://github.com/hemu1196/FixNora.git
cd FixNora/repair_app
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define-from-file=config/demo.json
```

### Legacy Local FastAPI Backend (`backend/`)
`start.command`, `compose.yaml`, `backend/`, and `repair_app/legacy/main.dart` preserve the earlier SQLite-backed demo for reference.

## Testing

- As documented in [`PHASE01_IMPLEMENTATION.md`](PHASE01_IMPLEMENTATION.md), `flutter analyze` reported no issues and `flutter test` passed 7 tests at Phase 02 checkpoint. *(Not re-executed in this documentation audit environment.)*
- `backend/tests/test_flow.py` contains 6 pytest functions covering auth/roles, technician uploads, workflow/documents/payments, addresses/messages, catalog reset, and restart persistence.

## Known Limitations

- Both root-level Flutter scaffold directories (`android/`, `ios/`, etc.) and nested `repair_app/` exist in the repository; `repair_app/` is the active package.
- Supabase's default built-in SMTP is limited to 2 emails/hour; no external mail provider is configured.
- No GitHub Actions CI workflow or `.env.example` template is currently included.

## Roadmap (Planned)

- Provision the hosted Supabase project, apply migrations, and deploy `validate-upload`.
- Consolidate duplicate root Flutter scaffold files with `repair_app/`.
- Produce and verify the Android release APK and capture authentic screenshots.
- Add GitHub Actions CI for `flutter analyze`, `flutter test`, and backend `pytest`.

## Author

**Hemachandra Pinjala** ([@hemu1196](https://github.com/hemu1196))

## License

No license file is currently included in this repository. All rights remain reserved by the author unless a license is explicitly added.
