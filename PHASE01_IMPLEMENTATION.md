# FixNora Phase 01 implementation status

## Implemented locally

- Added an ordered Supabase SQL schema for user profiles, the three allowed roles, businesses and memberships, technician approval, service catalog, bookings and estimates, demo financial records, messaging, tracking, device passports, support, audit, and AI usage tracking.
- Added constrained PostgreSQL fields, UUID keys, timestamps, indexes, paise amounts, private verification buckets, a validated upload Edge Function, Realtime publication, and transaction-safe functions for profile changes, application review, booking creation and assignment, messaging, and notifications.
- Added read policies for owners, assigned technicians, approved business memberships, admins, public catalog records, and active-booking location sharing. Client writes to privileged tables remain revoked; callers use permission-checking RPCs.
- Replaced the runnable Flutter entry point with Supabase Auth session restoration, secure token storage, callback handling, role-aware foundation screens, email confirmation, password reset, profile management, business and technician applications, and admin review screens. The previous booking portal remains in `repair_app/legacy/main.dart`.
- Added Bengaluru catalog seed data, a non-destructive synthetic demo provisioner, and live tests that use real user sessions.
- Created a Git checkpoint before Phase 01 work. The original project archive is at `/private/tmp/fixnora-before-phase01-20261130.tar.gz`.
- Verification: `flutter analyze` reports no issues and `flutter test` passes all seven tests. The seed and live cloud scripts pass Python syntax compilation. The existing backend suite could not run because `pytest` is unavailable in the system Python. `git diff --check` is clean.
- The Android release APK has not been produced. The first build found and led to a fix for Kotlin's reserved `in` package identifier; a second attempt remained in Gradle without visible progress and was stopped. A fresh release build is still needed.

## Phase 02 progress

- Added `202611300006_phase02_operations.sql` with server-enforced booking transitions, technician estimate submission, customer estimate approval/rejection, idempotent simulated payments, invoice creation after successful demo payment, one-review-per-booking support, and support ticket creation.
- Extended the Flutter dashboard with customer booking creation, booking/job lists, technician travel action, demo payment, invoice PDF preview through the device print/share surface, service catalogue, payment history, and support tickets.
- `flutter analyze` reports no issues and all seven Flutter tests pass after the Phase 02 changes.
- Hosted migration deployment and authenticated cloud workflow tests remain pending until the Supabase project is configured with client-safe app settings and the ordered migrations are applied.
- Continued Phase 02 with device/passport creation for customers, booking cancellation, admin service activation, and admin demo-refund RPCs. Added a customer Devices section to the Flutter dashboard.

## Legacy data handling

The current SQLite file contains 14 service categories and 28 services, all still present in the existing SQLite demo. The hosted catalog seed recreates those 14 categories and their 28 standard service entries, plus the six Bengaluru service areas. The SQLite file has no bookings, addresses, uploads, or payment records. It has three legacy demo users; their password hashes are deliberately not copied into Supabase Auth. The cloud provisioner creates six new synthetic accounts (two customers, three technicians, one admin) with fresh random passwords in the ignored local credentials file.

## Cloud setup still required

- No Supabase project has been created yet; no project ID, URL, or client key can truthfully be recorded. The dashboard is signed into the FixNora FREE organization and has a project creation form prepared for `fixnora-demo` in South Asia (Mumbai). A generated database password and the Create action are still pending.
- After project creation, apply migrations, deploy the upload function, configure the callback URL and email settings, then write the client-safe project URL/key to the ignored local build config.
- Run the provisioning and authenticated RLS test scripts against the hosted project, then build and launch the Android APK against that hosted project.
- Email confirmation and recovery delivery depend on SMTP. Supabase's default email provider is limited to 2 emails per hour and best-effort delivery. No external mail provider is configured.

## Free plan notes

The Supabase Free plan currently includes 500 MB of database storage and 1 GB of file storage. Free projects with low activity may pause after a week. The built-in Auth email service is limited to 2 messages per hour and uses best-effort delivery. Review [current plan limits](https://supabase.com/pricing) and [Auth SMTP limits](https://supabase.com/docs/guides/auth/auth-smtp) before real usage. This demo adds no paid service, payment method, or subscription.
