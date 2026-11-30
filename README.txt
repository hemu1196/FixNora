FIXNORA — LOCAL DEVELOPMENT WEBSITE

Location: /Users/navadeep/Desktop/fixnora

START
Double-click start.command in Finder, or run:
  cd /Users/navadeep/Desktop/fixnora
  ./start.command
Open http://127.0.0.1:8080
API documentation: http://127.0.0.1:8000/docs
Keep the terminal open. Control-C stops both services.
If the current preview is already running, do not start a second copy.

TRY THE COMPLETE FLOW
1. Customer Demo: Book a repair, choose an appliance, issue, address and slot.
2. Admin Demo: Dispatch desk > Assign expert.
3. Technician Demo: Accept > Start trip > Arrived > Start diagnosis.
4. Create quote. Add each part using Add spare part before sending.
5. Customer Demo: Review quote > Approve quote.
6. Technician Demo: Complete repair; provide notes and two photos.
7. Customer Demo: Confirm completion and sandbox payment.
8. View the digital invoice; Admin can inspect the balanced ledger and audit trail.

All demo users use password Demo@12345:
customer@fixnora.demo / technician@fixnora.demo / admin@fixnora.demo
Demo mode is deliberately enabled for LOCAL testing. Do not expose this server publicly.

IMPLEMENTED
- Flutter Web UI, plus generated Android and iOS projects.
- Eight categories, three Bengaluru areas, responsive customer/technician/admin portals.
- FastAPI, SQLAlchemy async persistence, Argon2id, JWT access tokens and rotating refresh sessions.
- Public customer registration rejects extra fields such as role.
- Admin-only 72-hour hashed, single-use technician invitations.
- Technician verification, suspension, availability and skill/area assignment checks.
- Booking state checks, itemized quotes, approval, completion photos, sandbox payments.
- Integer-paise amounts, configurable commission, balanced transaction ledger and booking audit records.
- In-app digital receipts; no downloadable PDF yet.
- Auto-refresh every 12 seconds while signed in (polling, not WebSocket push).

VALIDATION
Backend: cd backend && ../.venv/bin/python -m pytest -q
Frontend: cd repair_app && flutter analyze && flutter build web --release
Two backend integration scenarios exercise many assertions: full booking workflow,
role restrictions, blocked transitions, duplicate payment prevention, arithmetic,
invitation reuse and refresh-token reuse.

POSTGRESQL 16 CONFIGURATION
Docker is not installed on this machine. compose.yaml is supplied for a future installation.
Set POSTGRES_PASSWORD, run docker compose up -d, and set:
DATABASE_URL=postgresql+asyncpg://fixnora:YOUR_PASSWORD@localhost:5432/fixnora
Currently the running demo uses SQLite at backend/fixnora.db.
PostgreSQL execution and concurrency behavior have not been tested.

PRODUCTION WORK STILL REQUIRED
This is a functional development implementation, not the complete commercial release.
- Split the compact API and Flutter state into modular services and Riverpod/Provider layers.
- Add normalized tables with database uniqueness/foreign-key constraints and Alembic migrations;
  current prototype uses JSON-backed records and startup schema creation.
- Add persisted saved-address management, explicit URL role routing, and logout/session management UI.
- Add password reset, rate limiting, durable secret management and fuller security/audit coverage.
- Add real payment provider verification and payout transfers if moving beyond sandbox.
- Store/validate photos in object storage rather than database data URLs.
- Add downloadable PDF invoices, notification delivery and automated UI/accessibility tests.
- Test Android/iOS builds and device networking; these targets are generated but not built.
- Add production hosting, TLS, backups and monitoring.

Outside local demo mode, set FIXNORA_DEMO=false and a strong JWT_SECRET.
Build Flutter with --dart-define=DEMO_MODE=false and --dart-define=API_URL=https://your-api.
Provision the first admin through backend/scripts/create_superadmin.py with those same settings.
No public admin registration endpoint exists.
