create extension if not exists pgcrypto with schema extensions;

create type public.staff_role as enum ('owner','manager','finance','supervisor','cashier','trainer');
create type public.person_status as enum ('prospek','trial','aktif','cuti','tenggang','expired','diblokir','dibatalkan');
create type public.payment_method as enum ('tunai','qris_statis','transfer','edc');
create type public.payment_status as enum ('menunggu_verifikasi','terverifikasi','void');
create type public.checkin_method as enum ('qr_dinamis','qr_statis','manual');
create type public.item_type as enum ('membership','registrasi','biaya_cuti','biaya_transfer','trial','produk','lainnya');

-- Tenant & cabang
create table public.gyms (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  created_at timestamptz not null default now()
);

create table public.gym_settings (
  gym_id uuid primary key references public.gyms(id) on delete cascade,
  grace_days int not null default 14,
  freeze_min_days int not null default 7,
  freeze_max_days int not null default 30,
  freeze_max_days_per_year int not null default 60,
  freeze_max_count_per_year int not null default 2,
  freeze_min_package_months int not null default 3,
  installment_block_days int not null default 7,
  offline_cache_hours int not null default 24,
  updated_at timestamptz not null default now()
);

create table public.branches (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  name text not null,
  address text,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.staff (
  id uuid primary key default gen_random_uuid(),
  user_id uuid unique references auth.users(id) on delete set null,
  gym_id uuid not null references public.gyms(id),
  branch_id uuid references public.branches(id),
  full_name text not null,
  phone text,
  role public.staff_role not null,
  is_active boolean not null default true,
  supervisor_pin_hash text,
  created_at timestamptz not null default now()
);

-- Prospek, trial, dan member dalam satu entitas
create table public.persons (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  home_branch_id uuid references public.branches(id),
  full_name text not null,
  phone text not null,
  email text,
  address text,
  birth_date date,
  gender text,
  emergency_contact_name text,
  emergency_contact_phone text,
  photo_path text,
  status public.person_status not null default 'prospek',
  notes text,
  created_by uuid references public.staff(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint persons_phone_unik unique (gym_id, phone),
  constraint persons_data_member_lengkap check (
    status in ('prospek','trial')
    or (email is not null and address is not null and photo_path is not null)
  )
);

-- Rahasia QR dipisah agar tidak terbaca kasir
create table public.person_secrets (
  person_id uuid primary key references public.persons(id) on delete cascade,
  qr_secret text not null default encode(extensions.gen_random_bytes(20), 'hex'),
  qr_version int not null default 1,
  rotated_at timestamptz not null default now()
);

-- Waiver & T&C
create table public.waiver_documents (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  version int not null,
  title text not null,
  body_md text not null,
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  unique (gym_id, version)
);

create table public.waiver_signatures (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  person_id uuid not null references public.persons(id),
  document_id uuid not null references public.waiver_documents(id),
  signature_path text not null,
  signing_photo_path text not null,
  pdf_path text,
  pdf_sha256 text,
  consent_photo boolean not null,
  consent_health boolean not null default false,
  consent_marketing boolean not null default false,
  guardian_name text,
  device_info text,
  witnessed_by uuid references public.staff(id),
  signed_at timestamptz not null default now(),
  constraint waiver_wajib_setuju_foto check (consent_photo)
);

-- Paket & membership
create table public.membership_packages (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  name text not null,
  duration_months int not null check (duration_months between 1 and 24),
  price numeric(12,0) not null check (price >= 0),
  registration_fee numeric(12,0) not null default 0 check (registration_fee >= 0),
  allow_freeze boolean not null default false,
  allow_installment boolean not null default false,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.memberships (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  person_id uuid not null references public.persons(id),
  package_id uuid not null references public.membership_packages(id),
  branch_id uuid references public.branches(id),
  start_date date not null,
  end_date date not null,
  price_snapshot numeric(12,0) not null,
  package_name_snapshot text not null,
  sold_by uuid references public.staff(id),
  status text not null default 'aktif' check (status in ('aktif','selesai','dibatalkan','ditransfer')),
  created_at timestamptz not null default now(),
  check (end_date >= start_date)
);

create table public.freezes (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  membership_id uuid not null references public.memberships(id),
  start_date date not null,
  planned_end_date date not null,
  actual_end_date date,
  reason text not null,
  doctor_letter_path text,
  fee numeric(12,0) not null default 0,
  requested_by uuid references public.staff(id),
  approved_by uuid references public.staff(id),
  created_at timestamptz not null default now(),
  check (planned_end_date >= start_date),
  check (actual_end_date is null or actual_end_date >= start_date)
);

create table public.trials (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  person_id uuid not null references public.persons(id),
  branch_id uuid not null references public.branches(id),
  trial_date date not null,
  slot_start time not null,
  slot_end time not null,
  converted_membership_id uuid references public.memberships(id),
  created_by uuid references public.staff(id),
  created_at timestamptz not null default now(),
  check (slot_end > slot_start)
);
-- Satu trial per orang (orang unik per nomor HP)
create unique index trials_satu_per_orang on public.trials(person_id);

-- Kasir: shift, penjualan, pembayaran
create table public.shifts (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  branch_id uuid not null references public.branches(id),
  cashier_id uuid not null references public.staff(id),
  opened_at timestamptz not null default now(),
  opening_float numeric(12,0) not null default 0,
  closed_at timestamptz,
  counted_cash numeric(12,0),
  expected_cash numeric(12,0),
  variance numeric(12,0) generated always as (counted_cash - expected_cash) stored,
  close_note text
);
create unique index shifts_satu_terbuka_per_kasir on public.shifts(cashier_id) where closed_at is null;

create table public.sales (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  branch_id uuid not null references public.branches(id),
  shift_id uuid not null references public.shifts(id),
  person_id uuid references public.persons(id),
  receipt_no text not null,
  total numeric(12,0) not null check (total >= 0),
  status text not null default 'aktif' check (status in ('aktif','void')),
  void_reason text,
  voided_by uuid references public.staff(id),
  voided_at timestamptz,
  is_offline boolean not null default false,
  created_by uuid not null references public.staff(id),
  created_at timestamptz not null default now(),
  unique (gym_id, receipt_no)
);

create table public.sale_items (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  sale_id uuid not null references public.sales(id),
  item_type public.item_type not null,
  department text not null,
  description text not null,
  qty int not null default 1 check (qty > 0),
  unit_price numeric(12,0) not null check (unit_price >= 0),
  discount numeric(12,0) not null default 0 check (discount >= 0),
  line_total numeric(12,0) generated always as (qty * unit_price - discount) stored,
  membership_id uuid references public.memberships(id)
);

create table public.bank_mutations (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  account_label text,
  trx_at timestamptz not null,
  description text not null default '',
  amount numeric(12,0) not null,
  import_batch uuid not null,
  imported_by uuid references public.staff(id),
  imported_at timestamptz not null default now(),
  unique (gym_id, trx_at, amount, description)
);

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  branch_id uuid not null references public.branches(id),
  sale_id uuid not null references public.sales(id),
  shift_id uuid not null references public.shifts(id),
  method public.payment_method not null,
  amount numeric(12,0) not null check (amount > 0),
  status public.payment_status not null default 'menunggu_verifikasi',
  reference text,
  received_by uuid not null references public.staff(id),
  received_at timestamptz not null default now(),
  verified_by uuid references public.staff(id),
  verified_at timestamptz,
  bank_mutation_id uuid unique references public.bank_mutations(id),
  void_reason text,
  voided_by uuid references public.staff(id),
  voided_at timestamptz
);

-- Check-in
create table public.checkins (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  branch_id uuid not null references public.branches(id),
  person_id uuid not null references public.persons(id),
  checkin_at timestamptz not null default now(),
  checkout_at timestamptz,
  method public.checkin_method not null,
  face_confirmed boolean not null default false,
  confirmed_by uuid references public.staff(id),
  is_offline boolean not null default false,
  device_id text,
  offline_seq bigint,
  auto_checkout boolean not null default false,
  override_reason text,
  override_by uuid references public.staff(id),
  check (checkout_at is null or checkout_at >= checkin_at),
  check (method <> 'qr_statis' or face_confirmed)
);
-- Anti-passback: hanya boleh satu check-in terbuka per orang
create unique index checkins_antipassback on public.checkins(person_id) where checkout_at is null;

-- Audit log
create table public.audit_log (
  id bigserial primary key,
  gym_id uuid,
  table_name text not null,
  row_id uuid,
  action text not null,
  old_data jsonb,
  new_data jsonb,
  actor_user uuid,
  at timestamptz not null default now()
);

-- Index yang sering dipakai
create index on public.persons(gym_id, status);
create index on public.memberships(person_id, end_date);
create index on public.checkins(gym_id, checkin_at);
create index on public.payments(gym_id, status, received_at);
create index on public.sales(shift_id);
create index on public.sale_items(sale_id);
create index on public.freezes(membership_id);
create index on public.audit_log(gym_id, table_name, at);
