-- FixNora Phase 03: advanced, free-tier-ready primitives.
create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(), booking_id uuid unique,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.conversation_participants (
  id uuid primary key default gen_random_uuid(), conversation_id uuid not null references public.conversations(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade, last_read_at timestamptz,
  unique(conversation_id, profile_id), created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(), conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id), client_message_id uuid not null unique,
  body text not null check(length(body) between 1 and 3000), created_at timestamptz not null default now()
);
create table if not exists public.technician_current_locations (
  id uuid primary key default gen_random_uuid(), booking_id uuid unique, technician_id uuid not null references public.profiles(id),
  latitude numeric(9,6) not null check(latitude between -90 and 90), longitude numeric(9,6) not null check(longitude between -180 and 180),
  accuracy_m numeric(8,2), measured_at timestamptz not null, updated_at timestamptz not null default now()
);
create table if not exists public.device_passport_tokens (
  id uuid primary key default gen_random_uuid(), device_id uuid not null, token_hash text not null unique,
  revoked_at timestamptz, expires_at timestamptz, created_at timestamptz not null default now()
);
create table if not exists public.device_repair_history (
  id uuid primary key default gen_random_uuid(), device_id uuid not null, booking_id uuid not null unique,
  summary text not null, work_performed text not null default '', repair_cost_paise bigint,
  warranty_start date, warranty_end date, warranty_terms text, invoice_id uuid, created_at timestamptz not null default now()
);
create table if not exists public.ai_assistance_requests (
  id uuid primary key default gen_random_uuid(), requester_id uuid not null references public.profiles(id),
  mode text not null check(mode in ('customer_diagnosis','technician_assistance','recommendation')),
  input_hash text not null, response jsonb not null default '{}'::jsonb, provider text not null default 'rule_based_fallback',
  created_at timestamptz not null default now()
);

-- Phase 01 already owns conversations, messages, technician locations and
-- device_repair_history. Extend those tables instead of recreating them.
alter table public.messages
  add column if not exists client_message_id uuid;
update public.messages
set client_message_id = id
where client_message_id is null;
alter table public.messages
  alter column client_message_id set not null;
create unique index if not exists messages_client_message_id_key
  on public.messages(client_message_id);

alter table public.technician_current_locations
  add column if not exists accuracy_m numeric(8,2);

alter table public.device_repair_history
  add column if not exists work_performed text not null default '',
  add column if not exists repair_cost_paise bigint,
  add column if not exists warranty_start date,
  add column if not exists warranty_end date,
  add column if not exists warranty_terms text,
  add column if not exists invoice_id uuid;
alter table public.conversations enable row level security;
alter table public.conversation_participants enable row level security;
alter table public.messages enable row level security;
alter table public.technician_current_locations enable row level security;
alter table public.device_passport_tokens enable row level security;
alter table public.device_repair_history enable row level security;
alter table public.ai_assistance_requests enable row level security;
grant select, insert, update on public.conversations, public.conversation_participants, public.messages, public.technician_current_locations, public.device_passport_tokens, public.device_repair_history, public.ai_assistance_requests to authenticated;
create index if not exists idx_messages_conversation_created on public.messages(conversation_id, created_at desc);
create index if not exists idx_locations_booking on public.technician_current_locations(booking_id);
create index if not exists idx_history_passport on public.device_repair_history(passport_id, created_at desc);
