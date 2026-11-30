# FixNora Phase 03 implementation

This phase adds the free-tier-ready foundation for advanced features without
introducing paid services or new user roles.

## Implemented locally

- Added a Phase 03 Supabase migration at
  `supabase/migrations/202611300008_phase03_advanced.sql`.
- Added data primitives for booking conversations, idempotent messages,
  technician latest-location updates, opaque device-passport token hashes,
  repair history/warranty fields, and AI assistance audit records.
- Added customer and technician **AI Help** navigation in the Flutter web app.
- Added a deterministic, conservative rule-based fallback for smoke/gas,
  water/leaks, cooling/heating, and general repair symptoms.
- Added privacy and safety copy: no identity, address, GPS, or document data is
  sent to an AI provider, and dangerous work is routed to qualified technicians.

## Deployment prerequisites

The migration is intentionally committed as a local artifact and has not been
applied to the hosted Supabase project yet. Before enabling production flows,
apply it through the Supabase migration pipeline, then add policies that scope
each conversation, location, passport, and history row to the booking owner or
assigned technician. Gemini/FCM credentials and Edge Functions must remain
server-side; never put provider secrets in Flutter or QR payloads.

## Verification

`flutter analyze` passes with no issues after the Phase 03 changes.
