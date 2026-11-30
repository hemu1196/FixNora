# FixNora — Phase 01: Foundation and Free Cloud Backend

Act as a senior Flutter, PostgreSQL, Supabase, backend, cloud infrastructure, and application security engineer.

Implement Phase 01 directly in the existing repository:

`/Users/navadeep/Desktop/fixnora`

## Goal

Deliver a basic Android demo for an India-focused doorstep repair marketplace using Flutter and Supabase Free where available. The product has exactly three application roles: `customer`, `technician`, and `admin`. A repair business is a database entity and membership relationship; it is not a fourth application role.

Do not implement subscriptions, inventory, white-label branding, service-center bookings, pickup/drop services, website hosting, or paid billing in this phase.

## Execution rules

- Inspect the existing Flutter app, backend, SQLite data, dependencies, configuration, tests, and documentation before changing code.
- Preserve useful working behavior. Move or refactor code instead of silently deleting it.
- Create a Git checkpoint or recoverable archive before significant changes.
- Implement and verify the work; do not provide instructions in place of implementation.
- Use the existing state-management approach unless a migration is clearly justified.
- Do not request passwords, OTPs, database passwords, service-role keys, or access tokens in chat.
- Ask the user only when an authentication handoff, account ownership decision, permission-sensitive browser action, API credential, paid service, or other consequential decision is required.
- Never enable billing, purchase a subscription, or enter payment information.
- Record unavailable integrations and incomplete hosted steps honestly.

## Architecture

- Flutter/Dart for Android and web preview.
- Supabase Free for hosted PostgreSQL, Auth, private Storage, and selectively enabled Realtime.
- PostgreSQL functions and Edge Functions for privileged operations and upload validation.
- No local server is required by the final Android app.
- Keep client configuration separate from server credentials. Only the Supabase project URL and client-safe publishable/anon key may reach Flutter.
- Keep `config/demo.example.json` or an equivalent secrets-free template in Git. Ignore real config files.

Supabase Free availability, quotas, regional availability, email delivery limits, and inactivity behavior must be verified from current official documentation. Do not imply that a free plan is guaranteed forever.

## Existing data

Inspect the existing SQLite backend and preserve compatible catalog/business logic. Migrate only non-sensitive, compatible demo data. Do not migrate legacy password hashes into Supabase Auth. Create fresh synthetic cloud accounts through authorized server-side tooling and keep their credentials in an ignored local file with restrictive permissions.

## Database

Create ordered, versioned migrations for the following entities, adjusting names and relationships where needed:

- Identity: `profiles`, `technician_profiles`, `technician_documents`.
- Businesses: `businesses`, `business_memberships`, `business_documents`.
- Catalog: `service_categories`, `services`, `service_areas`, `business_services`, `business_service_areas`.
- Customer and booking flow: `customer_addresses`, `service_requests`, `bookings`, `booking_assignments`, `booking_status_history`, `inspections`, `repair_estimates`, `estimate_items`, `estimate_approvals`, `repair_records`.
- Finance demo records: `demo_payments`, `demo_refunds`, `invoices`.
- Communication and operations: `notifications`, `conversations`, `conversation_participants`, `messages`, `device_push_tokens`, `technician_current_locations`.
- Device Passport: `customer_devices`, `device_passports`, `device_repair_history`, `replaced_components`, `warranties`, `passport_access_tokens`.
- Support and audit: `reviews`, `support_tickets`, `audit_logs`, `application_settings`, `ai_usage_tracking`.

Use UUID keys, foreign keys, timestamps, indexes, unique constraints, check constraints, and transaction-safe state transitions. Store currency as integer paise. Store timestamps as `timestamptz` and display them in IST. Include business identifiers where useful for future SaaS expansion. Do not create subscription or inventory tables.

## Authentication and roles

Use real Supabase email/password authentication with persistent sessions, email confirmation where configured, password recovery, logout, protected navigation, loading states, duplicate-account handling, invalid-login handling, password visibility toggling, and suspension/session-expiry handling.

Customer registration is public. Technician registration is public but creates a pending technician application. Admin has no public registration and must be provisioned through authorized server-side tooling.

Technician status values are `pending`, `approved`, `rejected`, and `suspended`. Only approved, unsuspended technicians may receive or accept assignments. Users must not be able to change their own role or approval status.

## Business registration

Support multiple businesses without an application-level count limit. Technicians may submit business registration or membership requests with business name, contact details, address, service categories, service areas, and optional synthetic supporting documents. Admin approves or rejects businesses and memberships. Business membership must not reveal unrelated technicians' private records. Independent technicians remain supported.

## Security

Enable RLS on every public application table exposed through Supabase. Enforce policies and server-side functions for:

- Customer-owned addresses, devices, bookings, payments, and invoices.
- Assigned technician booking access and only the minimum necessary customer information.
- Pending/suspended technician restrictions.
- Business and membership isolation.
- Participant-only conversations and messages.
- Admin-only review and account-management operations.
- Public access only to active, approved catalog and service-area records.
- Private technician and business documents.
- Active-booking-only location access.
- Client denial for arbitrary financial mutations.

Use secure `SECURITY DEFINER` functions only where necessary, with explicit permission checks and a safe `search_path`. Add audit records for privileged actions. Do not rely on hidden Flutter buttons for authorization.

## Storage

Create private buckets only for Phase 01 needs: technician verification documents and business verification documents. If profile photos or device attachments are not implemented in this phase, document them as deferred instead of creating unused buckets. Validate size, MIME type, extension, and file signatures in a server-side Edge Function. Use synthetic demo documents only.

## Foundation UI

Implement functional Flutter screens for splash/loading, login, customer registration, technician registration, forgot password, technician document submission/status, business registration, role-specific dashboard shells, profile, settings, and logout. Use consistent Material 3 FixNora branding. Keep the previous working booking portal available in a legacy location if it is not yet part of the new foundation flow.

## Demo seed data

Create a non-destructive, repeatable seed script containing:

- Two customers.
- Two approved technicians.
- One pending technician.
- One admin.
- Two businesses, including an independent technician scenario.
- Existing catalog categories/services where compatible.
- Example Indian service areas.

Do not delete user-created records. Never print service-role keys or passwords. Keep generated credentials in an ignored local file with mode `0600`.

## Tests and verification

Run and report:

- Flutter static analysis and Flutter tests.
- Python syntax checks and the existing backend tests when dependencies are available.
- Authenticated cloud tests using real user JWT sessions, covering invalid login, duplicate registration, session refresh, role escalation denial, pending-technician restrictions, business isolation, private upload access, database persistence, booking idempotency, financial-write denial, suspension behavior, and RLS.
- A release Android build when the required SDK/toolchain is available.

Do not claim hosted connectivity, email delivery, Android release output, or RLS verification until the corresponding check actually ran.

## Deliverables

- Updated existing Flutter project.
- Ordered Supabase migrations.
- Storage/Realtime configuration relevant to implemented features.
- Edge Functions and seed scripts.
- Secure RLS policies and privileged operations.
- Environment configuration template with no secrets.
- Test results and free-tier notes.
- Phase 01 implementation report with actual project status and blockers.

## Completion gate

Phase 01 is complete only when the Android app connects to the hosted project, all three roles authenticate through Supabase, required records persist, RLS and role restrictions are verified with authenticated sessions, and no mandatory local backend remains. If a hosted project, credentials, email provider, or build toolchain is unavailable, stop at that boundary and report the exact blocker. Do not claim completion and do not start Phase 02 automatically.

Start Phase 01 implementation now.
