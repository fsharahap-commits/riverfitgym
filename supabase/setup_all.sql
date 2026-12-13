-- River Fit — gabungan semua migrasi. Tempel di Supabase → SQL Editor → Run, SEKALI saja di project kosong.

-- ===== 20261211041931_fase1_01_tabel_inti.sql =====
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

-- ===== 20261211042010_fase1_02_pengaman_antifraud.sql =====
-- updated_at otomatis
create or replace function public.tg_set_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin new.updated_at := now(); return new; end $$;

create trigger trg_persons_updated before update on public.persons for each row execute function public.tg_set_updated_at();
create trigger trg_packages_updated before update on public.membership_packages for each row execute function public.tg_set_updated_at();
create trigger trg_settings_updated before update on public.gym_settings for each row execute function public.tg_set_updated_at();

-- Audit log: dicatat database, tidak bisa dilewati aplikasi
create or replace function public.tg_audit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_old jsonb; v_new jsonb; v_gym uuid; v_id uuid;
begin
  if tg_op in ('UPDATE','DELETE') then v_old := to_jsonb(old); end if;
  if tg_op in ('INSERT','UPDATE') then v_new := to_jsonb(new); end if;
  v_gym := nullif(coalesce(v_new->>'gym_id', v_old->>'gym_id'), '')::uuid;
  v_id  := nullif(coalesce(v_new->>'id', v_old->>'id'), '')::uuid;
  insert into public.audit_log(gym_id, table_name, row_id, action, old_data, new_data, actor_user)
  values (v_gym, tg_table_name, v_id, tg_op, v_old, v_new, auth.uid());
  return coalesce(new, old);
end $$;

do $$
declare t text;
begin
  foreach t in array array['gym_settings','branches','staff','persons','waiver_documents','waiver_signatures',
    'membership_packages','memberships','freezes','trials','shifts','sales','sale_items','bank_mutations','payments','checkins']
  loop
    execute format('create trigger trg_audit_%1$s after insert or update or delete on public.%1$I for each row execute function public.tg_audit()', t);
  end loop;
end $$;

-- Audit log tidak bisa diubah atau dihapus oleh siapa pun
create or replace function public.tg_audit_immutable() returns trigger
language plpgsql set search_path = '' as $$
begin raise exception 'Audit log tidak dapat diubah atau dihapus.'; end $$;
create trigger trg_audit_log_immutable before update or delete on public.audit_log
for each row execute function public.tg_audit_immutable();

-- Tidak ada hapus: hanya void / pembatalan dengan alasan
create or replace function public.tg_block_delete() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'Hapus data tidak diizinkan pada tabel %. Gunakan void atau pembatalan dengan alasan.', tg_table_name;
end $$;

do $$
declare t text;
begin
  foreach t in array array['persons','waiver_signatures','membership_packages','memberships','freezes','trials',
    'shifts','sales','sale_items','bank_mutations','payments','checkins','staff','waiver_documents']
  loop
    execute format('create trigger trg_nodelete_%1$s before delete on public.%1$I for each row execute function public.tg_block_delete()', t);
  end loop;
end $$;

-- Rahasia QR dibuat otomatis untuk setiap orang baru
create or replace function public.tg_person_secret() returns trigger
language plpgsql security definer set search_path = '' as $$
begin insert into public.person_secrets(person_id) values (new.id); return new; end $$;
create trigger trg_person_secret after insert on public.persons for each row execute function public.tg_person_secret();

-- Pembayaran: nominal & metode terkunci; void wajib alasan + supervisor; verifikasi tidak bisa mundur
create or replace function public.tg_payments_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.amount <> old.amount or new.method <> old.method or new.sale_id <> old.sale_id
     or new.received_by <> old.received_by or new.received_at <> old.received_at or new.shift_id <> old.shift_id then
    raise exception 'Nominal, metode, shift, dan penerima pembayaran tidak boleh diubah.';
  end if;
  if old.status = 'void' then
    raise exception 'Pembayaran yang sudah void tidak bisa diubah.';
  end if;
  if old.status = 'terverifikasi' and new.status = 'menunggu_verifikasi' then
    raise exception 'Status terverifikasi tidak bisa dikembalikan.';
  end if;
  if new.status = 'terverifikasi' and old.status <> 'terverifikasi' then
    if new.verified_by is null then raise exception 'Verifikasi wajib mencatat verifikator.'; end if;
    new.verified_at := coalesce(new.verified_at, now());
  end if;
  if new.status = 'void' then
    if new.voided_by is null or coalesce(length(trim(new.void_reason)),0) < 5 then
      raise exception 'Void wajib disertai alasan (min. 5 karakter) dan supervisor yang menyetujui.';
    end if;
    if new.voided_by = old.received_by then
      raise exception 'Void harus disetujui orang lain, bukan penerima pembayaran.';
    end if;
    new.voided_at := now();
  end if;
  return new;
end $$;
create trigger trg_payments_guard before update on public.payments for each row execute function public.tg_payments_guard();

-- Penjualan: total terkunci; void wajib alasan + orang kedua
create or replace function public.tg_sales_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.total <> old.total or new.shift_id <> old.shift_id or new.created_by <> old.created_by or new.receipt_no <> old.receipt_no then
    raise exception 'Total, shift, nomor struk, dan pembuat transaksi tidak boleh diubah.';
  end if;
  if old.status = 'void' then raise exception 'Transaksi yang sudah void tidak bisa diubah.'; end if;
  if new.status = 'void' then
    if new.voided_by is null or coalesce(length(trim(new.void_reason)),0) < 5 then
      raise exception 'Void wajib disertai alasan dan supervisor.';
    end if;
    if new.voided_by = old.created_by then
      raise exception 'Void harus disetujui orang lain, bukan kasir pembuat transaksi.';
    end if;
    new.voided_at := now();
  end if;
  return new;
end $$;
create trigger trg_sales_guard before update on public.sales for each row execute function public.tg_sales_guard();

-- Item penjualan tidak bisa diubah setelah dibuat
create or replace function public.tg_immutable_row() returns trigger
language plpgsql set search_path = '' as $$
begin raise exception 'Baris pada tabel % tidak boleh diubah setelah dibuat.', tg_table_name; end $$;
create trigger trg_sale_items_immutable before update on public.sale_items for each row execute function public.tg_immutable_row();
create trigger trg_waiver_sign_immutable before update on public.waiver_signatures for each row execute function public.tg_immutable_row();

-- Membership: harga snapshot terkunci; tanggal akhir hanya berubah lewat cuti atau approval owner
create or replace function public.tg_memberships_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.price_snapshot <> old.price_snapshot or new.package_id <> old.package_id or new.person_id <> old.person_id then
    raise exception 'Harga, paket, dan pemilik membership tidak boleh diubah.';
  end if;
  if new.end_date <> old.end_date and coalesce(current_setting('gym.allow_end_date_change', true), '') <> 'on' then
    raise exception 'Tanggal akhir membership hanya bisa berubah lewat cuti, perpanjangan, atau approval owner.';
  end if;
  return new;
end $$;
create trigger trg_memberships_guard before update on public.memberships for each row execute function public.tg_memberships_guard();

-- Cuti: tidak boleh mundur, durasi sesuai pengaturan, maksimal per 12 bulan
create or replace function public.tg_freeze_insert_guard() returns trigger
language plpgsql set search_path = '' as $$
declare s public.gym_settings; v_days int; v_person uuid; v_count int; v_used int; v_months int;
begin
  if new.start_date < (now() at time zone 'Asia/Jakarta')::date then
    raise exception 'Cuti tidak boleh berlaku mundur (backdate).';
  end if;
  select * into s from public.gym_settings where gym_id = new.gym_id;
  select m.person_id, p.duration_months into v_person, v_months
    from public.memberships m join public.membership_packages p on p.id = m.package_id
    where m.id = new.membership_id;
  if s.gym_id is not null then
    v_days := new.planned_end_date - new.start_date + 1;
    if v_days < s.freeze_min_days or v_days > s.freeze_max_days then
      raise exception 'Durasi cuti harus % sampai % hari.', s.freeze_min_days, s.freeze_max_days;
    end if;
    if v_months < s.freeze_min_package_months then
      raise exception 'Cuti hanya untuk paket minimal % bulan.', s.freeze_min_package_months;
    end if;
    select count(*), coalesce(sum(coalesce(f.actual_end_date, f.planned_end_date + 1) - f.start_date), 0)
      into v_count, v_used
      from public.freezes f join public.memberships m on m.id = f.membership_id
      where m.person_id = v_person and f.start_date > new.start_date - 365;
    if v_count + 1 > s.freeze_max_count_per_year then
      raise exception 'Batas % kali cuti per 12 bulan sudah tercapai.', s.freeze_max_count_per_year;
    end if;
    if v_used + v_days > s.freeze_max_days_per_year then
      raise exception 'Total cuti melebihi % hari per 12 bulan.', s.freeze_max_days_per_year;
    end if;
  end if;
  return new;
end $$;
create trigger trg_freeze_insert_guard before insert on public.freezes for each row execute function public.tg_freeze_insert_guard();

-- Cuti selesai: tanggal akhir membership diperpanjang sebanyak hari yang benar-benar dipakai
create or replace function public.tg_freeze_end() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.actual_end_date is null and new.actual_end_date is not null then
    perform set_config('gym.allow_end_date_change', 'on', true);
    update public.memberships
       set end_date = end_date + (new.actual_end_date - new.start_date)
     where id = new.membership_id;
    perform set_config('gym.allow_end_date_change', 'off', true);
  elsif old.actual_end_date is not null and new.actual_end_date is distinct from old.actual_end_date then
    raise exception 'Tanggal selesai cuti yang sudah tercatat tidak bisa diubah.';
  end if;
  return new;
end $$;
create trigger trg_freeze_end after update on public.freezes for each row execute function public.tg_freeze_end();

-- Check-in: hanya status yang berhak; trial hanya di slotnya; pengecualian wajib alasan + supervisor
create or replace function public.tg_checkin_guard() returns trigger
language plpgsql set search_path = '' as $$
declare v_status public.person_status; v_ok boolean; v_local timestamp;
begin
  select status into v_status from public.persons where id = new.person_id;
  v_local := new.checkin_at at time zone 'Asia/Jakarta';
  if v_status in ('aktif','cuti') then
    return new;
  end if;
  if v_status = 'trial' then
    select exists (
      select 1 from public.trials t
      where t.person_id = new.person_id
        and t.trial_date = v_local::date
        and v_local::time between (t.slot_start - interval '15 minutes') and t.slot_end
    ) into v_ok;
    if v_ok then return new; end if;
  end if;
  if new.is_offline then
    return new; -- divalidasi ulang saat sinkron dan masuk daftar pengecualian
  end if;
  if new.override_by is not null and coalesce(length(trim(new.override_reason)),0) >= 5 then
    return new;
  end if;
  raise exception 'Check-in ditolak: status %.', v_status;
end $$;
create trigger trg_checkin_guard before insert on public.checkins for each row execute function public.tg_checkin_guard();

-- Check-in saat cuti mengakhiri cuti otomatis
create or replace function public.tg_checkin_end_freeze() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_day date;
begin
  if (select status from public.persons where id = new.person_id) = 'cuti' then
    v_day := (new.checkin_at at time zone 'Asia/Jakarta')::date;
    update public.freezes f
       set actual_end_date = greatest(v_day, f.start_date)
      from public.memberships m
     where m.id = f.membership_id and m.person_id = new.person_id
       and f.actual_end_date is null and f.start_date <= v_day;
    update public.persons set status = 'aktif' where id = new.person_id;
  end if;
  return new;
end $$;
create trigger trg_checkin_end_freeze after insert on public.checkins for each row execute function public.tg_checkin_end_freeze();

-- ===== 20261211042033_fase1_03_hak_akses_rls.sql =====
-- Fungsi bantu: gym & peran staf yang sedang login
create or replace function public.my_gym_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select gym_id from public.staff where user_id = auth.uid() and is_active limit 1
$$;

create or replace function public.my_staff_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select id from public.staff where user_id = auth.uid() and is_active limit 1
$$;

create or replace function public.has_role(roles public.staff_role[]) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.staff where user_id = auth.uid() and is_active and role = any(roles))
$$;

revoke execute on function public.my_gym_id() from anon;
revoke execute on function public.my_staff_id() from anon;
revoke execute on function public.has_role(public.staff_role[]) from anon;

-- Aktifkan RLS di semua tabel
do $$
declare t text;
begin
  foreach t in array array['gyms','gym_settings','branches','staff','persons','person_secrets','waiver_documents',
    'waiver_signatures','membership_packages','memberships','freezes','trials','shifts','sales','sale_items',
    'bank_mutations','payments','checkins','audit_log']
  loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end $$;

-- Gym sendiri saja
create policy gyms_select on public.gyms for select to authenticated using (id = public.my_gym_id());

-- Tabel operasional: semua staf aktif di gym yang sama boleh baca & tulis (tanpa hapus)
do $$
declare t text;
begin
  foreach t in array array['persons','waiver_signatures','memberships','freezes','trials','shifts','sales','sale_items','payments','checkins']
  loop
    execute format('create policy %1$s_select on public.%1$I for select to authenticated using (gym_id = public.my_gym_id())', t);
    execute format('create policy %1$s_insert on public.%1$I for insert to authenticated with check (gym_id = public.my_gym_id())', t);
  end loop;
end $$;

-- Update dibatasi per tabel
create policy persons_update on public.persons for update to authenticated
  using (gym_id = public.my_gym_id()) with check (gym_id = public.my_gym_id());
create policy memberships_update on public.memberships for update to authenticated
  using (gym_id = public.my_gym_id() and public.has_role(array['owner','manager','supervisor']::public.staff_role[]))
  with check (gym_id = public.my_gym_id());
create policy freezes_update on public.freezes for update to authenticated
  using (gym_id = public.my_gym_id() and public.has_role(array['owner','manager','supervisor']::public.staff_role[]))
  with check (gym_id = public.my_gym_id());
create policy trials_update on public.trials for update to authenticated
  using (gym_id = public.my_gym_id()) with check (gym_id = public.my_gym_id());
-- Kasir hanya boleh menutup shift miliknya sendiri
create policy shifts_update on public.shifts for update to authenticated
  using (gym_id = public.my_gym_id() and (cashier_id = public.my_staff_id()
         or public.has_role(array['owner','manager']::public.staff_role[])))
  with check (gym_id = public.my_gym_id());
-- Void & verifikasi pembayaran hanya supervisor ke atas / finance
create policy sales_update on public.sales for update to authenticated
  using (gym_id = public.my_gym_id() and public.has_role(array['owner','manager','supervisor']::public.staff_role[]))
  with check (gym_id = public.my_gym_id());
create policy payments_update on public.payments for update to authenticated
  using (gym_id = public.my_gym_id() and public.has_role(array['owner','manager','supervisor','finance']::public.staff_role[]))
  with check (gym_id = public.my_gym_id());
create policy checkins_update on public.checkins for update to authenticated
  using (gym_id = public.my_gym_id()) with check (gym_id = public.my_gym_id());

-- Master data: baca semua staf, ubah hanya owner/manager
do $$
declare t text;
begin
  foreach t in array array['gym_settings','branches','staff','membership_packages','waiver_documents']
  loop
    execute format('create policy %1$s_select on public.%1$I for select to authenticated using (gym_id = public.my_gym_id())', t);
    execute format('create policy %1$s_insert on public.%1$I for insert to authenticated with check (gym_id = public.my_gym_id() and public.has_role(array[''owner'',''manager'']::public.staff_role[]))', t);
    execute format('create policy %1$s_update on public.%1$I for update to authenticated using (gym_id = public.my_gym_id() and public.has_role(array[''owner'',''manager'']::public.staff_role[])) with check (gym_id = public.my_gym_id())', t);
  end loop;
end $$;

-- Mutasi bank: hanya finance & owner
create policy bank_mutations_select on public.bank_mutations for select to authenticated
  using (gym_id = public.my_gym_id() and public.has_role(array['owner','manager','finance']::public.staff_role[]));
create policy bank_mutations_insert on public.bank_mutations for insert to authenticated
  with check (gym_id = public.my_gym_id() and public.has_role(array['owner','finance']::public.staff_role[]));

-- Audit log: hanya owner & manager yang bisa membaca
create policy audit_log_select on public.audit_log for select to authenticated
  using (gym_id = public.my_gym_id() and public.has_role(array['owner','manager']::public.staff_role[]));

-- person_secrets: tidak ada policy = tidak bisa diakses dari aplikasi; hanya lewat fungsi server

-- Storage privat untuk foto member dan dokumen waiver
insert into storage.buckets (id, name, public) values ('member-photos','member-photos', false), ('waivers','waivers', false)
on conflict (id) do nothing;

create policy "staf baca file gym sendiri" on storage.objects for select to authenticated
  using (bucket_id in ('member-photos','waivers') and (storage.foldername(name))[1] = public.my_gym_id()::text);
create policy "staf unggah file gym sendiri" on storage.objects for insert to authenticated
  with check (bucket_id in ('member-photos','waivers') and (storage.foldername(name))[1] = public.my_gym_id()::text);

-- ===== 20261211042049_fase1_04_kunci_fungsi_internal.sql =====
-- Pindahkan fungsi bantu RLS ke schema privat yang tidak diekspos lewat API
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

alter function public.my_gym_id() set schema private;
alter function public.my_staff_id() set schema private;
alter function public.has_role(public.staff_role[]) set schema private;

revoke execute on function private.my_gym_id() from public, anon;
revoke execute on function private.my_staff_id() from public, anon;
revoke execute on function private.has_role(public.staff_role[]) from public, anon;
grant execute on function private.my_gym_id() to authenticated;
grant execute on function private.my_staff_id() to authenticated;
grant execute on function private.has_role(public.staff_role[]) to authenticated;

-- Fungsi trigger tidak boleh dipanggil langsung lewat API
do $$
declare f text;
begin
  foreach f in array array['tg_audit()','tg_checkin_end_freeze()','tg_freeze_end()','tg_person_secret()',
    'tg_set_updated_at()','tg_audit_immutable()','tg_block_delete()','tg_payments_guard()','tg_sales_guard()',
    'tg_immutable_row()','tg_memberships_guard()','tg_freeze_insert_guard()','tg_checkin_guard()']
  loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
  end loop;
end $$;

-- ===== 20261212090000_fase2_01_paket_tambahan_pt_kelas.sql =====
-- Fase 2.01 — Paket tambahan (PT, kelas, biaya lain) + aturan PT yang disetujui owner 12 Des 2026:
-- 1) hanya member aktif  2) mulai hari ini s/d maks 30 hari  3) tidak boleh melewati membership
-- 4) cuti memperpanjang  5) sisa sesi hangus, perpanjangan khusus owner

create or replace function private.today_jkt() returns date
language sql stable set search_path = '' as $$ select (now() at time zone 'Asia/Jakarta')::date $$;
grant execute on function private.today_jkt() to authenticated;

-- Katalog membership basic & master data lain: hanya owner yang boleh menambah/mengubah
do $$
declare t text;
begin
  foreach t in array array['membership_packages','branches','gym_settings','waiver_documents','staff']
  loop
    execute format('drop policy if exists %1$s_insert on public.%1$I', t);
    execute format('drop policy if exists %1$s_update on public.%1$I', t);
    execute format('create policy %1$s_insert on public.%1$I for insert to authenticated with check (gym_id = private.my_gym_id() and private.has_role(array[''owner'']::public.staff_role[]))', t);
    execute format('create policy %1$s_update on public.%1$I for update to authenticated using (gym_id = private.my_gym_id() and private.has_role(array[''owner'']::public.staff_role[])) with check (gym_id = private.my_gym_id())', t);
  end loop;
end $$;

create table public.addon_packages (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  category text not null check (category in ('pt','kelas','lain')),
  name text not null check (length(trim(name)) > 0),
  duration_months int check (duration_months between 0 and 24),
  sessions int check (sessions >= 0),
  class_type text,
  price numeric(12,0) not null check (price > 0),
  allow_freeze boolean not null default true,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint addon_pt_rules check (category <> 'pt' or (duration_months >= 1 and sessions >= 1)),
  constraint addon_kelas_rules check (category <> 'kelas' or (sessions is not null and class_type is not null and duration_months is not null)),
  constraint addon_lain_rules check (category <> 'lain' or (sessions is null and coalesce(duration_months,0) = 0))
);
create unique index addon_packages_name_uq on public.addon_packages (gym_id, lower(trim(name)));
create unique index membership_packages_name_uq on public.membership_packages (gym_id, lower(trim(name)));

create table public.addon_subscriptions (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  person_id uuid not null references public.persons(id),
  package_id uuid not null references public.addon_packages(id),
  membership_id uuid references public.memberships(id),
  trainer_id uuid references public.staff(id),
  category text not null default 'pt',
  package_name_snapshot text not null default '',
  price_snapshot numeric(12,0) not null default 0,
  purchase_date date not null default (now() at time zone 'Asia/Jakarta')::date,
  start_date date not null default (now() at time zone 'Asia/Jakarta')::date,
  end_date date not null default (now() at time zone 'Asia/Jakarta')::date,
  sessions_total int not null default 0,
  sessions_used int not null default 0 check (sessions_used >= 0),
  status text not null default 'aktif' check (status in ('aktif','selesai','hangus','dibatalkan')),
  sold_by uuid references public.staff(id),
  created_at timestamptz not null default now()
);
create index addon_subscriptions_person_idx on public.addon_subscriptions (person_id, status);
create index addon_subscriptions_trainer_idx on public.addon_subscriptions (trainer_id, status);

create table public.addon_extensions (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  subscription_id uuid not null references public.addon_subscriptions(id),
  days int not null check (days between 1 and 90),
  reason text not null check (length(trim(reason)) >= 10),
  evidence_path text,
  approved_by uuid not null references public.staff(id),
  created_at timestamptz not null default now()
);

alter table public.sale_items add column addon_subscription_id uuid references public.addon_subscriptions(id);
alter type public.item_type add value if not exists 'paket_pt';
alter type public.item_type add value if not exists 'paket_kelas';

-- Sampai tanggal berapa member tercover membership aktif tanpa jeda, mulai dari tanggal tertentu
create or replace function private.membership_coverage_end(p_person uuid, p_from date)
returns date language plpgsql stable security definer set search_path = '' as $$
declare v_end date := null; r record;
begin
  for r in select start_date, end_date from public.memberships
           where person_id = p_person and status = 'aktif' and end_date >= p_from
           order by start_date loop
    if v_end is null then
      if r.start_date > p_from then return null; end if;
      v_end := r.end_date;
    elsif r.start_date <= v_end + 1 then
      v_end := greatest(v_end, r.end_date);
    else
      exit;
    end if;
  end loop;
  return v_end;
end $$;

create or replace function public.tg_addon_insert_guard()
returns trigger language plpgsql security definer set search_path = '' as $$
declare pkg public.addon_packages; v_cover date; v_mid uuid; v_role public.staff_role; v_today date := private.today_jkt();
begin
  select * into pkg from public.addon_packages where id = new.package_id;
  if pkg.id is null or pkg.gym_id <> new.gym_id then raise exception 'Paket tidak ditemukan.'; end if;
  if not pkg.is_active then raise exception 'Paket % sudah tidak dijual.', pkg.name; end if;
  if pkg.category = 'lain' then raise exception 'Biaya lain dijual sebagai item transaksi biasa, bukan paket tambahan.'; end if;

  new.start_date := coalesce(new.start_date, v_today);
  if new.start_date < v_today then raise exception 'Tanggal mulai tidak boleh mundur.'; end if;
  if new.start_date > v_today + 30 then raise exception 'Tanggal mulai maksimal 30 hari dari hari ini.'; end if;

  new.category := pkg.category;
  new.package_name_snapshot := pkg.name;
  new.price_snapshot := pkg.price;
  new.sessions_total := coalesce(pkg.sessions, 0);
  new.sessions_used := 0;
  new.status := 'aktif';
  new.purchase_date := v_today;
  new.end_date := case when coalesce(pkg.duration_months,0) = 0 then new.start_date
                       else (new.start_date + make_interval(months => pkg.duration_months) - interval '1 day')::date end;

  v_cover := private.membership_coverage_end(new.person_id, new.start_date);
  if v_cover is null then
    raise exception 'Member belum punya membership aktif pada %. PT dan kelas hanya untuk member aktif.', new.start_date;
  end if;
  if v_cover < new.end_date then
    raise exception 'Masa paket sampai % melewati membership yang berakhir %. Perpanjang membership dulu di transaksi yang sama.', new.end_date, v_cover;
  end if;
  select id into v_mid from public.memberships
   where person_id = new.person_id and status = 'aktif' and start_date <= new.start_date and end_date >= new.start_date
   order by end_date desc limit 1;
  new.membership_id := v_mid;

  if pkg.category = 'pt' then
    select role into v_role from public.staff where id = new.trainer_id and gym_id = new.gym_id and is_active;
    if v_role is distinct from 'trainer' then raise exception 'Paket PT wajib memilih personal trainer yang aktif.'; end if;
  end if;
  return new;
end $$;

create or replace function public.tg_addon_update_guard()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_today date := private.today_jkt();
begin
  if new.person_id <> old.person_id or new.package_id <> old.package_id or new.price_snapshot <> old.price_snapshot
     or new.sessions_total <> old.sessions_total or new.start_date <> old.start_date or new.purchase_date <> old.purchase_date
     or new.category <> old.category or new.gym_id <> old.gym_id then
    raise exception 'Data pembelian paket tidak boleh diubah. Gunakan pembatalan atau perpanjangan resmi.';
  end if;
  if new.end_date <> old.end_date and coalesce(current_setting('gym.allow_addon_end_change', true), '') <> 'on' then
    raise exception 'Masa berlaku paket hanya bisa berubah lewat cuti membership atau perpanjangan owner.';
  end if;
  if new.sessions_used < old.sessions_used then raise exception 'Sesi yang sudah terpakai tidak bisa dikembalikan.'; end if;
  if new.sessions_used > old.sessions_used then
    if old.sessions_total > 0 and new.sessions_used > old.sessions_total then raise exception 'Sesi sudah habis.'; end if;
    if old.status <> 'aktif' or v_today < old.start_date or v_today > new.end_date then
      raise exception 'Paket tidak aktif hari ini (status %, masa % s/d %).', old.status, old.start_date, new.end_date;
    end if;
    if private.membership_coverage_end(old.person_id, v_today) is null then
      raise exception 'Membership member tidak aktif hari ini. Sesi tidak bisa dipakai.';
    end if;
    if old.sessions_total > 0 and new.sessions_used = old.sessions_total then new.status := 'selesai'; end if;
  end if;
  if old.status in ('selesai','dibatalkan') and new.status <> old.status then raise exception 'Status paket sudah final.'; end if;
  if old.status = 'hangus' and new.status = 'aktif' and coalesce(current_setting('gym.allow_addon_end_change', true), '') <> 'on' then
    raise exception 'Paket hangus hanya bisa aktif lagi lewat perpanjangan owner.';
  end if;
  return new;
end $$;

create or replace function public.tg_addon_extension_apply()
returns trigger language plpgsql security definer set search_path = '' as $$
declare sub public.addon_subscriptions; v_new_end date; v_cover date; v_role public.staff_role; v_today date := private.today_jkt();
begin
  select role into v_role from public.staff where id = new.approved_by and gym_id = new.gym_id and is_active;
  if v_role is distinct from 'owner' then raise exception 'Perpanjangan masa paket hanya bisa disetujui owner.'; end if;
  if auth.uid() is not null and new.approved_by is distinct from private.my_staff_id() then
    raise exception 'Persetujuan harus atas nama akun owner yang sedang login.';
  end if;
  select * into sub from public.addon_subscriptions where id = new.subscription_id for update;
  if sub.id is null or sub.gym_id <> new.gym_id then raise exception 'Paket tidak ditemukan.'; end if;
  if sub.status not in ('aktif','hangus') then raise exception 'Paket berstatus % tidak bisa diperpanjang.', sub.status; end if;
  v_new_end := greatest(sub.end_date, v_today) + new.days;
  v_cover := private.membership_coverage_end(sub.person_id, greatest(sub.start_date, v_today));
  if v_cover is null or v_cover < v_new_end then
    raise exception 'Perpanjangan sampai % melewati membership (berakhir %). Perpanjang membership dulu.', v_new_end, coalesce(v_cover::text, 'tidak aktif');
  end if;
  perform set_config('gym.allow_addon_end_change', 'on', true);
  update public.addon_subscriptions set end_date = v_new_end, status = 'aktif' where id = sub.id;
  perform set_config('gym.allow_addon_end_change', 'off', true);
  return new;
end $$;

-- Cuti membership ikut memperpanjang PT/kelas
create or replace function public.tg_freeze_end()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_days int; v_person uuid;
begin
  if old.actual_end_date is null and new.actual_end_date is not null then
    v_days := new.actual_end_date - new.start_date;
    perform set_config('gym.allow_end_date_change', 'on', true);
    update public.memberships set end_date = end_date + v_days where id = new.membership_id
      returning person_id into v_person;
    perform set_config('gym.allow_end_date_change', 'off', true);
    if v_days > 0 then
      perform set_config('gym.allow_addon_end_change', 'on', true);
      update public.addon_subscriptions s set end_date = s.end_date + v_days
        from public.addon_packages p
       where s.package_id = p.id and p.allow_freeze and s.person_id = v_person
         and s.status = 'aktif' and s.end_date >= new.start_date;
      perform set_config('gym.allow_addon_end_change', 'off', true);
    end if;
  elsif old.actual_end_date is not null and new.actual_end_date is distinct from old.actual_end_date then
    raise exception 'Tanggal selesai cuti yang sudah tercatat tidak bisa diubah.';
  end if;
  return new;
end $$;

-- Dijalankan harian: sisa sesi hangus saat masa paket berakhir
create or replace function private.expire_addons()
returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  update public.addon_subscriptions set status = 'hangus'
   where status = 'aktif' and end_date < private.today_jkt();
  get diagnostics n = row_count;
  return n;
end $$;

create trigger trg_addon_packages_updated before update on public.addon_packages for each row execute function public.tg_set_updated_at();
create trigger trg_addon_insert_guard before insert on public.addon_subscriptions for each row execute function public.tg_addon_insert_guard();
create trigger trg_addon_update_guard before update on public.addon_subscriptions for each row execute function public.tg_addon_update_guard();
create trigger trg_addon_extension_apply after insert on public.addon_extensions for each row execute function public.tg_addon_extension_apply();
create trigger trg_addon_ext_immutable before update on public.addon_extensions for each row execute function public.tg_immutable_row();
do $$ declare t text; begin
  foreach t in array array['addon_packages','addon_subscriptions','addon_extensions'] loop
    execute format('create trigger trg_audit_%1$s after insert or update or delete on public.%1$s for each row execute function public.tg_audit()', t);
    execute format('create trigger trg_nodelete_%1$s before delete on public.%1$s for each row execute function public.tg_block_delete()', t);
  end loop;
end $$;

alter table public.addon_packages enable row level security;
alter table public.addon_subscriptions enable row level security;
alter table public.addon_extensions enable row level security;
create policy addon_packages_select on public.addon_packages for select to authenticated using (gym_id = private.my_gym_id());
create policy addon_packages_insert on public.addon_packages for insert to authenticated
  with check (gym_id = private.my_gym_id() and private.has_role(array['owner']::public.staff_role[]));
create policy addon_packages_update on public.addon_packages for update to authenticated
  using (gym_id = private.my_gym_id() and private.has_role(array['owner']::public.staff_role[])) with check (gym_id = private.my_gym_id());
create policy addon_subs_select on public.addon_subscriptions for select to authenticated using (gym_id = private.my_gym_id());
create policy addon_subs_insert on public.addon_subscriptions for insert to authenticated
  with check (gym_id = private.my_gym_id() and private.has_role(array['owner','manager','supervisor','cashier']::public.staff_role[]));
create policy addon_subs_update on public.addon_subscriptions for update to authenticated
  using (gym_id = private.my_gym_id() and private.has_role(array['owner','manager']::public.staff_role[])) with check (gym_id = private.my_gym_id());
create policy addon_ext_select on public.addon_extensions for select to authenticated using (gym_id = private.my_gym_id());
create policy addon_ext_insert on public.addon_extensions for insert to authenticated
  with check (gym_id = private.my_gym_id() and private.has_role(array['owner']::public.staff_role[]));

revoke execute on function public.tg_addon_insert_guard(), public.tg_addon_update_guard(), public.tg_addon_extension_apply(), public.tg_freeze_end() from public, anon, authenticated;
revoke execute on function private.membership_coverage_end(uuid, date), private.expire_addons() from public, anon, authenticated;

-- ===== 20261212090100_fase2_02_akun_dan_rpc.sql =====
-- Fase 2.02 — Akun staf & member, setup owner pertama, dan fungsi server untuk aplikasi
-- (daftar member, jual PT/kelas, QR dinamis, check-in/out, shift kasir)

alter table public.staff add column email text;
create unique index staff_email_uq on public.staff (gym_id, lower(email));
alter table public.persons add column user_id uuid unique references auth.users(id) on delete set null;

create sequence public.receipt_seq;

create or replace function private.my_person_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select id from public.persons where user_id = auth.uid() limit 1
$$;
create or replace function private.my_branch_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select coalesce(s.branch_id, (select b.id from public.branches b where b.gym_id = s.gym_id and b.is_active order by b.created_at limit 1))
    from public.staff s where s.user_id = auth.uid() and s.is_active limit 1
$$;
revoke execute on function private.my_person_id(), private.my_branch_id() from public, anon;
grant execute on function private.my_person_id(), private.my_branch_id() to authenticated;

-- Member hanya bisa membaca datanya sendiri
create policy persons_self on public.persons for select to authenticated using (user_id = auth.uid());
create policy memberships_self on public.memberships for select to authenticated using (person_id = private.my_person_id());
create policy addon_subs_self on public.addon_subscriptions for select to authenticated using (person_id = private.my_person_id());
create policy checkins_self on public.checkins for select to authenticated using (person_id = private.my_person_id());
create policy gyms_member on public.gyms for select to authenticated
  using (id = (select p.gym_id from public.persons p where p.user_id = auth.uid()));
create policy staff_trainer_for_member on public.staff for select to authenticated
  using (role = 'trainer' and gym_id = (select p.gym_id from public.persons p where p.user_id = auth.uid()));
create policy member_own_photo on storage.objects for select to authenticated
  using (bucket_id = 'member-photos' and name = (select p.photo_path from public.persons p where p.user_id = auth.uid()));

-- Siapa yang login: staf (dengan peran) atau member. Menautkan akun ke data staf/member lewat email.
create or replace function public.app_whoami() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := auth.uid(); v_email text := lower(coalesce(auth.jwt()->>'email', '')); s public.staff; p public.persons; v_gyms int;
begin
  if v_uid is null then return jsonb_build_object('kind','none'); end if;
  select * into s from public.staff where user_id = v_uid and is_active limit 1;
  if s.id is null and v_email <> '' then
    update public.staff set user_id = v_uid where user_id is null and is_active and lower(email) = v_email returning * into s;
  end if;
  if s.id is not null then
    return jsonb_build_object('kind','staff','role',s.role,'staff_id',s.id,'gym_id',s.gym_id,'branch_id',private.my_branch_id(),
      'full_name',s.full_name,'gym_name',(select name from public.gyms where id = s.gym_id));
  end if;
  select * into p from public.persons where user_id = v_uid limit 1;
  if p.id is null and v_email <> '' then
    update public.persons set user_id = v_uid
     where id = (select id from public.persons where user_id is null and lower(email) = v_email
                  and status not in ('prospek','dibatalkan') order by created_at desc limit 1)
     returning * into p;
  end if;
  if p.id is not null then
    return jsonb_build_object('kind','member','person_id',p.id,'gym_id',p.gym_id,'full_name',p.full_name,'status',p.status,
      'gym_name',(select name from public.gyms where id = p.gym_id));
  end if;
  select count(*) into v_gyms from public.gyms;
  return jsonb_build_object('kind','none','needs_setup', v_gyms = 0, 'email', v_email);
end $$;

-- Setup pertama: hanya bisa dipakai sekali, saat database masih kosong. Pemanggil menjadi owner.
create or replace function public.app_setup_gym(p_gym_name text, p_branch_name text, p_owner_name text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_gym uuid; v_branch uuid;
begin
  if auth.uid() is null then raise exception 'Harus login dulu.'; end if;
  perform pg_advisory_xact_lock(4242);
  if exists (select 1 from public.gyms) then raise exception 'Gym sudah pernah dibuat. Minta owner menambahkan akun Anda.'; end if;
  if coalesce(length(trim(p_gym_name)),0) < 2 or coalesce(length(trim(p_owner_name)),0) < 2 then raise exception 'Nama gym dan nama owner wajib diisi.'; end if;
  insert into public.gyms(name) values (trim(p_gym_name)) returning id into v_gym;
  insert into public.gym_settings(gym_id) values (v_gym);
  insert into public.branches(gym_id, name) values (v_gym, coalesce(nullif(trim(p_branch_name),''), 'Cabang utama')) returning id into v_branch;
  insert into public.staff(user_id, gym_id, branch_id, full_name, role, email)
  values (auth.uid(), v_gym, v_branch, trim(p_owner_name), 'owner', lower(auth.jwt()->>'email'));
  return v_gym;
end $$;

-- Owner menambah akun staf (staf login dengan email yang sama)
create or replace function public.staff_invite(p_full_name text, p_email text, p_role public.staff_role, p_phone text default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not private.has_role(array['owner']::public.staff_role[]) then raise exception 'Hanya owner yang bisa menambah pengguna.'; end if;
  if p_role = 'owner' then raise exception 'Akun owner tidak bisa dibuat dari sini.'; end if;
  if position('@' in coalesce(p_email,'')) = 0 then raise exception 'Email tidak valid.'; end if;
  insert into public.staff(gym_id, branch_id, full_name, role, email, phone)
  values (private.my_gym_id(), private.my_branch_id(), trim(p_full_name), p_role, lower(trim(p_email)), nullif(trim(p_phone),''))
  returning id into v_id;
  return v_id;
end $$;

-- Shift kasir
create or replace function public.shift_open(p_opening_float numeric) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_staff uuid := private.my_staff_id();
begin
  if v_staff is null then raise exception 'Hanya staf yang bisa membuka shift.'; end if;
  if not private.has_role(array['owner','manager','supervisor','cashier']::public.staff_role[]) then raise exception 'Peran Anda tidak bisa membuka shift.'; end if;
  insert into public.shifts(gym_id, branch_id, cashier_id, opening_float)
  values (private.my_gym_id(), private.my_branch_id(), v_staff, greatest(coalesce(p_opening_float,0),0))
  returning id into v_id;
  return v_id;
exception when unique_violation then raise exception 'Anda masih punya shift yang terbuka.';
end $$;

create or replace function public.shift_close(p_counted_cash numeric, p_note text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare sh public.shifts; v_expected numeric;
begin
  select * into sh from public.shifts where cashier_id = private.my_staff_id() and closed_at is null for update;
  if sh.id is null then raise exception 'Tidak ada shift terbuka.'; end if;
  select sh.opening_float + coalesce(sum(amount),0) into v_expected
    from public.payments where shift_id = sh.id and method = 'tunai' and status <> 'void';
  update public.shifts set closed_at = now(), counted_cash = coalesce(p_counted_cash,0), expected_cash = v_expected, close_note = nullif(trim(p_note),'')
   where id = sh.id;
  return jsonb_build_object('expected', v_expected, 'counted', coalesce(p_counted_cash,0), 'variance', coalesce(p_counted_cash,0) - v_expected);
end $$;

create or replace function private.open_shift_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select id from public.shifts where cashier_id = private.my_staff_id() and closed_at is null limit 1
$$;

-- Paket tambahan dalam transaksi yang sama (dipakai daftar member & jual PT)
create or replace function private.add_addon(p_sale uuid, p_person uuid, p_package uuid, p_trainer uuid, p_start date) returns numeric
language plpgsql security definer set search_path = '' as $$
declare v_sub public.addon_subscriptions;
begin
  insert into public.addon_subscriptions(gym_id, person_id, package_id, trainer_id, start_date, sold_by)
  values (private.my_gym_id(), p_person, p_package, p_trainer, p_start, private.my_staff_id())
  returning * into v_sub;
  insert into public.sale_items(gym_id, sale_id, item_type, department, description, unit_price, addon_subscription_id)
  values (private.my_gym_id(), p_sale,
          case when v_sub.category = 'pt' then 'paket_pt'::public.item_type else 'paket_kelas'::public.item_type end,
          case when v_sub.category = 'pt' then 'Personal trainer' else 'Kelas' end,
          v_sub.package_name_snapshot || ' (' || to_char(v_sub.start_date,'DD/MM/YYYY') || ' s/d ' || to_char(v_sub.end_date,'DD/MM/YYYY') || ')',
          v_sub.price_snapshot, v_sub.id);
  return v_sub.price_snapshot;
end $$;

create or replace function private.add_membership(p_sale uuid, p_person uuid, p_package uuid, p_start date, p_with_reg boolean) returns numeric
language plpgsql security definer set search_path = '' as $$
declare pk public.membership_packages; v_mid uuid; v_total numeric := 0; v_end date;
begin
  select * into pk from public.membership_packages where id = p_package and gym_id = private.my_gym_id();
  if pk.id is null or not pk.is_active then raise exception 'Paket membership tidak ditemukan atau tidak dijual.'; end if;
  v_end := (p_start + make_interval(months => pk.duration_months) - interval '1 day')::date;
  insert into public.memberships(gym_id, person_id, package_id, branch_id, start_date, end_date, price_snapshot, package_name_snapshot, sold_by)
  values (private.my_gym_id(), p_person, pk.id, private.my_branch_id(), p_start, v_end, pk.price, pk.name, private.my_staff_id())
  returning id into v_mid;
  insert into public.sale_items(gym_id, sale_id, item_type, department, description, unit_price, membership_id)
  values (private.my_gym_id(), p_sale, 'membership', 'Membership', pk.name || ' (' || to_char(p_start,'DD/MM/YYYY') || ' s/d ' || to_char(v_end,'DD/MM/YYYY') || ')', pk.price, v_mid);
  v_total := pk.price;
  if p_with_reg and pk.registration_fee > 0 then
    insert into public.sale_items(gym_id, sale_id, item_type, department, description, unit_price)
    values (private.my_gym_id(), p_sale, 'registrasi', 'Membership', 'Biaya registrasi', pk.registration_fee);
    v_total := v_total + pk.registration_fee;
  end if;
  return v_total;
end $$;

create or replace function private.sale_total(p_sale uuid) returns numeric
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(line_total),0) from public.sale_items where sale_id = p_sale
$$;

-- Daftar member baru: data diri + membership + (opsional) PT/kelas + pembayaran, dalam satu transaksi
create or replace function public.register_member(
  p_full_name text, p_phone text, p_email text, p_address text, p_photo_path text,
  p_package_id uuid, p_method public.payment_method, p_reference text default null,
  p_addon_package_id uuid default null, p_trainer_id uuid default null, p_addon_start date default null,
  p_consent_marketing boolean default false
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_person uuid; v_sale uuid; v_today date := private.today_jkt(); v_total numeric; v_shift uuid := private.open_shift_id();
begin
  if not private.has_role(array['owner','manager','supervisor','cashier']::public.staff_role[]) then raise exception 'Peran Anda tidak bisa mendaftarkan member.'; end if;
  if v_shift is null then raise exception 'Buka shift kasir dulu sebelum mendaftarkan member.'; end if;
  if coalesce(trim(p_full_name),'') = '' or coalesce(trim(p_phone),'') = '' or coalesce(trim(p_email),'') = '' or coalesce(trim(p_address),'') = '' then
    raise exception 'Nama, no. HP, email, dan alamat wajib diisi.';
  end if;
  if coalesce(p_photo_path,'') = '' then raise exception 'Foto wajah wajib diambil.'; end if;
  insert into public.persons(gym_id, home_branch_id, full_name, phone, email, address, photo_path, status, created_by, notes)
  values (private.my_gym_id(), private.my_branch_id(), trim(p_full_name), regexp_replace(p_phone, '[^0-9+]', '', 'g'), lower(trim(p_email)), trim(p_address),
          p_photo_path, 'aktif', private.my_staff_id(), case when p_consent_marketing then 'setuju promosi' end)
  returning id into v_person;
  insert into public.sales(gym_id, branch_id, shift_id, person_id, receipt_no, total, created_by)
  values (private.my_gym_id(), (select branch_id from public.shifts where id = v_shift), v_shift, v_person,
          'RF' || to_char(now() at time zone 'Asia/Jakarta', 'YYMMDD') || '-' || lpad(nextval('public.receipt_seq')::text, 5, '0'), 0, private.my_staff_id())
  returning id into v_sale;
  perform private.add_membership(v_sale, v_person, p_package_id, v_today, true);
  if p_addon_package_id is not null then
    perform private.add_addon(v_sale, v_person, p_addon_package_id, p_trainer_id, coalesce(p_addon_start, v_today));
  end if;
  v_total := private.sale_total(v_sale);
  perform private.finish_sale(v_sale, v_total, p_method, p_reference);
  return jsonb_build_object('person_id', v_person, 'sale_id', v_sale, 'total', v_total,
    'receipt_no', (select receipt_no from public.sales where id = v_sale));
exception when unique_violation then
  raise exception 'No. HP ini sudah terdaftar. Cari member lama dan perpanjang membership-nya.';
end $$;

-- Total penjualan dikunci trigger; untuk penjualan bertahap, total ditetapkan sekali lewat flag
create or replace function private.finish_sale(p_sale uuid, p_total numeric, p_method public.payment_method, p_reference text) returns void
language plpgsql security definer set search_path = '' as $$
declare sl public.sales;
begin
  select * into sl from public.sales where id = p_sale;
  perform set_config('gym.allow_sale_total', 'on', true);
  update public.sales set total = p_total where id = p_sale;
  perform set_config('gym.allow_sale_total', 'off', true);
  if p_total > 0 then
    insert into public.payments(gym_id, branch_id, sale_id, shift_id, method, amount, status, reference, received_by)
    values (sl.gym_id, sl.branch_id, sl.id, sl.shift_id, p_method, p_total,
            case when p_method = 'tunai' then 'terverifikasi'::public.payment_status else 'menunggu_verifikasi'::public.payment_status end,
            nullif(trim(p_reference),''), sl.created_by);
  end if;
end $$;

create or replace function public.tg_sales_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.total <> old.total and not (old.total = 0 and coalesce(current_setting('gym.allow_sale_total', true), '') = 'on') then
    raise exception 'Total transaksi tidak boleh diubah.';
  end if;
  if new.shift_id <> old.shift_id or new.created_by <> old.created_by or new.receipt_no <> old.receipt_no then
    raise exception 'Shift, nomor struk, dan pembuat transaksi tidak boleh diubah.';
  end if;
  if old.status = 'void' then raise exception 'Transaksi yang sudah void tidak bisa diubah.'; end if;
  if new.status = 'void' then
    if new.voided_by is null or coalesce(length(trim(new.void_reason)),0) < 5 then
      raise exception 'Void wajib disertai alasan dan supervisor.';
    end if;
    if new.voided_by = old.created_by then
      raise exception 'Void harus disetujui orang lain, bukan kasir pembuat transaksi.';
    end if;
    new.voided_at := now();
  end if;
  return new;
end $$;

-- Jual PT / kelas ke member yang sudah ada, opsional sekaligus perpanjang membership (aturan 3)
create or replace function public.sell_addon(
  p_person_id uuid, p_addon_package_id uuid, p_trainer_id uuid, p_start date,
  p_method public.payment_method, p_reference text default null, p_extend_package_id uuid default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_sale uuid; v_total numeric; v_cover date; v_today date := private.today_jkt();
begin
  if not private.has_role(array['owner','manager','supervisor','cashier']::public.staff_role[]) then raise exception 'Peran Anda tidak bisa menjual paket.'; end if;
  if not exists (select 1 from public.persons where id = p_person_id and gym_id = private.my_gym_id()) then raise exception 'Member tidak ditemukan.'; end if;
  if private.open_shift_id() is null then raise exception 'Buka shift kasir dulu sebelum menerima pembayaran.'; end if;
  insert into public.sales(gym_id, branch_id, shift_id, person_id, receipt_no, total, created_by)
  values (private.my_gym_id(), (select branch_id from public.shifts where id = private.open_shift_id()), private.open_shift_id(), p_person_id,
          'RF' || to_char(now() at time zone 'Asia/Jakarta', 'YYMMDD') || '-' || lpad(nextval('public.receipt_seq')::text, 5, '0'), 0, private.my_staff_id())
  returning id into v_sale;
  if p_extend_package_id is not null then
    v_cover := private.membership_coverage_end(p_person_id, v_today);
    if v_cover is null then raise exception 'Membership sudah tidak aktif. Perpanjang lewat menu member terlebih dahulu.'; end if;
    perform private.add_membership(v_sale, p_person_id, p_extend_package_id, v_cover + 1, false);
  end if;
  perform private.add_addon(v_sale, p_person_id, p_addon_package_id, p_trainer_id, coalesce(p_start, v_today));
  v_total := private.sale_total(v_sale);
  perform private.finish_sale(v_sale, v_total, p_method, p_reference);
  return jsonb_build_object('sale_id', v_sale, 'total', v_total, 'receipt_no', (select receipt_no from public.sales where id = v_sale));
end $$;

-- QR dinamis member: berganti tiap 30 detik, ditandatangani rahasia per member
create or replace function private.qr_sig(p_person uuid, p_window bigint) returns text
language sql stable security definer set search_path = '' as $$
  select substr(encode(extensions.hmac(p_person::text || '.' || p_window::text, s.qr_secret || ':' || s.qr_version, 'sha256'), 'hex'), 1, 20)
    from public.person_secrets s where s.person_id = p_person
$$;

create or replace function public.member_qr_token() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_person uuid := private.my_person_id(); v_window bigint := floor(extract(epoch from now()) / 30);
begin
  if v_person is null then raise exception 'Akun ini belum tertaut ke data member.'; end if;
  return jsonb_build_object('token', 'RF1.' || v_person || '.' || v_window || '.' || private.qr_sig(v_person, v_window),
                            'expires_in', 30 - (floor(extract(epoch from now()))::bigint % 30));
end $$;

create or replace function private.verify_qr(p_token text) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare parts text[]; v_person uuid; v_window bigint; v_now bigint := floor(extract(epoch from now()) / 30);
begin
  parts := string_to_array(coalesce(p_token,''), '.');
  if array_length(parts,1) <> 4 or parts[1] <> 'RF1' then raise exception 'QR tidak dikenal.'; end if;
  begin v_person := parts[2]::uuid; v_window := parts[3]::bigint;
  exception when others then raise exception 'QR rusak.'; end;
  if abs(v_now - v_window) > 1 then raise exception 'QR sudah kedaluwarsa. Minta member membuka ulang aplikasi.'; end if;
  if private.qr_sig(v_person, v_window) is distinct from parts[4] then raise exception 'QR tidak valid.'; end if;
  if not exists (select 1 from public.persons where id = v_person and gym_id = private.my_gym_id()) then raise exception 'Member bukan dari gym ini.'; end if;
  return v_person;
end $$;

-- Pratinjau sebelum check-in: kasir mencocokkan wajah dengan foto registrasi
create or replace function public.checkin_preview(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_person uuid; p public.persons; v_end date; v_open boolean;
begin
  if private.my_staff_id() is null then raise exception 'Hanya staf.'; end if;
  v_person := private.verify_qr(p_token);
  select * into p from public.persons where id = v_person;
  v_end := private.membership_coverage_end(v_person, private.today_jkt());
  select exists(select 1 from public.checkins where person_id = v_person and checkout_at is null) into v_open;
  return jsonb_build_object('person_id', p.id, 'full_name', p.full_name, 'phone', p.phone, 'photo_path', p.photo_path,
    'status', p.status, 'membership_end', v_end, 'inside', v_open,
    'addons', coalesce((select jsonb_agg(jsonb_build_object('name', a.package_name_snapshot, 'left', a.sessions_total - a.sessions_used, 'end', a.end_date))
                         from public.addon_subscriptions a where a.person_id = v_person and a.status = 'aktif'), '[]'::jsonb));
end $$;

create or replace function public.checkin_confirm(p_token text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_person uuid; v_id uuid;
begin
  if private.my_staff_id() is null then raise exception 'Hanya staf.'; end if;
  v_person := private.verify_qr(p_token);
  if private.membership_coverage_end(v_person, private.today_jkt()) is null
     and (select status from public.persons where id = v_person) not in ('trial','cuti') then
    raise exception 'Membership tidak aktif. Arahkan member ke kasir untuk perpanjangan.';
  end if;
  insert into public.checkins(gym_id, branch_id, person_id, method, face_confirmed, confirmed_by)
  values (private.my_gym_id(), private.my_branch_id(), v_person, 'qr_dinamis', true, private.my_staff_id())
  returning id into v_id;
  return v_id;
exception when unique_violation then raise exception 'Member masih tercatat di dalam (anti-passback). Check-out dulu.';
end $$;

create or replace function public.checkout_self() returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  update public.checkins set checkout_at = now() where person_id = private.my_person_id() and checkout_at is null;
  return found;
end $$;

create or replace function public.checkout_assist(p_person_id uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if private.my_staff_id() is null then raise exception 'Hanya staf.'; end if;
  update public.checkins set checkout_at = now(), confirmed_by = coalesce(confirmed_by, private.my_staff_id())
   where person_id = p_person_id and gym_id = private.my_gym_id() and checkout_at is null;
  return found;
end $$;

-- Sesi PT dikonfirmasi member di aplikasinya (mengurangi sisa sesi + dasar insentif coach)
create or replace function public.member_confirm_pt_session(p_subscription_id uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare v_left int;
begin
  update public.addon_subscriptions set sessions_used = sessions_used + 1
   where id = p_subscription_id and person_id = private.my_person_id() and category = 'pt'
   returning sessions_total - sessions_used into v_left;
  if v_left is null then raise exception 'Paket PT tidak ditemukan.'; end if;
  return v_left;
end $$;

-- Hak eksekusi: fungsi aplikasi hanya untuk pengguna login; fungsi bantu tidak bisa dipanggil langsung
do $$
declare f text;
begin
  foreach f in array array['public.app_whoami()','public.app_setup_gym(text,text,text)','public.staff_invite(text,text,public.staff_role,text)',
    'public.shift_open(numeric)','public.shift_close(numeric,text)',
    'public.register_member(text,text,text,text,text,uuid,public.payment_method,text,uuid,uuid,date,boolean)',
    'public.sell_addon(uuid,uuid,uuid,date,public.payment_method,text,uuid)','public.member_qr_token()',
    'public.checkin_preview(text)','public.checkin_confirm(text)','public.checkout_self()','public.checkout_assist(uuid)',
    'public.member_confirm_pt_session(uuid)']
  loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['private.open_shift_id()',
    'private.add_addon(uuid,uuid,uuid,uuid,date)','private.add_membership(uuid,uuid,uuid,date,boolean)','private.sale_total(uuid)',
    'private.finish_sale(uuid,numeric,public.payment_method,text)','private.qr_sig(uuid,bigint)','private.verify_qr(text)']
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;
revoke execute on function public.tg_sales_guard() from public, anon, authenticated;

-- ===== 20261213090000_fase2_03_izin_tabel.sql =====
-- Fase 2.03 — Izin dasar tabel untuk pengguna login.
-- Project Supabase baru tidak otomatis memberi akses tabel buatan sendiri ke Data API.
-- Izin di sini hanya "pintu"; siapa boleh baca/ubah baris tetap diatur RLS per peran.
-- Tidak ada izin DELETE sama sekali (lapisan tambahan selain trigger anti-hapus).

grant usage on schema public to authenticated;
revoke all on all tables in schema public from anon;

grant select, insert, update on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- Rahasia QR tidak boleh terbaca dari aplikasi sama sekali
revoke all on public.person_secrets from authenticated, anon;
-- Audit log hanya bisa dibaca (ditulis oleh trigger)
revoke insert, update on public.audit_log from authenticated;

-- Tabel baru di masa depan otomatis mendapat izin yang sama (tetap dijaga RLS)
alter default privileges in schema public grant select, insert, update on tables to authenticated;
alter default privileges in schema public grant usage, select on sequences to authenticated;

-- ===== 20261213091000_fase2_04_izin_fungsi.sql =====
-- Fase 2.04 — Pastikan pengguna login bisa menjalankan fungsi aplikasi (idempoten, aman diulang).
-- Project Supabase baru tidak otomatis memberi izin EXECUTE; pengunjung (anon) tetap tidak boleh.
-- Hak per peran tetap dicek di dalam setiap fungsi (mis. staff_invite hanya owner).

grant usage on schema public to authenticated;
grant usage on schema private to authenticated;

do $$
declare f text;
begin
  foreach f in array array[
    'public.app_whoami()','public.app_setup_gym(text,text,text)','public.staff_invite(text,text,public.staff_role,text)',
    'public.shift_open(numeric)','public.shift_close(numeric,text)',
    'public.register_member(text,text,text,text,text,uuid,public.payment_method,text,uuid,uuid,date,boolean)',
    'public.sell_addon(uuid,uuid,uuid,date,public.payment_method,text,uuid)','public.member_qr_token()',
    'public.checkin_preview(text)','public.checkin_confirm(text)','public.checkout_self()','public.checkout_assist(uuid)',
    'public.member_confirm_pt_session(uuid)',
    'private.my_gym_id()','private.my_staff_id()','private.has_role(public.staff_role[])',
    'private.my_person_id()','private.my_branch_id()','private.today_jkt()']
  loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- ===== 20261213093000_fase2_05_cek_peran_langsung.sql =====
-- Fase 2.05 — Cek peran langsung dari baris staf yang login, dan sebutkan perannya di pesan error.

create or replace function private.my_role() returns public.staff_role
language sql stable security definer set search_path = '' as $$
  select role from public.staff where user_id = auth.uid() and is_active limit 1
$$;
revoke execute on function private.my_role() from public, anon;
grant execute on function private.my_role() to authenticated;

create or replace function public.shift_open(p_opening_float numeric) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_staff uuid := private.my_staff_id(); v_role public.staff_role := private.my_role();
begin
  if v_staff is null then raise exception 'Akun ini belum tertaut ke data staf yang aktif.'; end if;
  if v_role not in ('owner','manager','supervisor','cashier') then
    raise exception 'Peran Anda (%) tidak bisa membuka shift.', v_role;
  end if;
  insert into public.shifts(gym_id, branch_id, cashier_id, opening_float)
  values (private.my_gym_id(), private.my_branch_id(), v_staff, greatest(coalesce(p_opening_float,0),0))
  returning id into v_id;
  return v_id;
exception when unique_violation then raise exception 'Anda masih punya shift yang terbuka.';
end $$;
revoke execute on function public.shift_open(numeric) from public, anon;
grant execute on function public.shift_open(numeric) to authenticated;

-- ===== 20261213094000_fase2_06_has_role_lewat_my_role.sql =====
-- Fase 2.06 — has_role memakai private.my_role(), satu sumber kebenaran untuk peran staf yang login.
create or replace function private.has_role(roles public.staff_role[]) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.my_role() = any(roles), false)
$$;
revoke execute on function private.has_role(public.staff_role[]) from public, anon;
grant execute on function private.has_role(public.staff_role[]) to authenticated;

-- ===== 20261214090000_fase3_01_pos_stok.sql =====
-- Fase 3.01 — Kasir POS, produk, stok, opname, PIN supervisor
-- Stok = jumlah mutasi (tidak ada kolom stok yang bisa diedit). Mutasi tidak bisa diubah/dihapus.

create table public.products (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  category text not null,
  sku text,
  name text not null check (length(trim(name)) > 0),
  unit text not null default 'pcs',
  cost_price numeric(12,0) not null default 0 check (cost_price >= 0),
  sell_price numeric(12,0) not null check (sell_price > 0),
  min_stock int not null default 0 check (min_stock >= 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index products_name_uq on public.products (gym_id, lower(trim(name)));
create unique index products_sku_uq on public.products (gym_id, lower(trim(sku))) where sku is not null and trim(sku) <> '';

create table public.stock_moves (
  id uuid primary key default gen_random_uuid(),
  gym_id uuid not null references public.gyms(id),
  product_id uuid not null references public.products(id),
  qty int not null check (qty <> 0),
  kind text not null check (kind in ('awal','beli','jual','opname','void')),
  sale_id uuid references public.sales(id),
  note text,
  created_by uuid references public.staff(id),
  created_at timestamptz not null default now()
);
create index stock_moves_product_idx on public.stock_moves (product_id, created_at);

alter table public.sale_items add column product_id uuid references public.products(id);

create view public.product_stock with (security_invoker = true) as
  select p.id as product_id, p.gym_id, coalesce(sum(m.qty), 0)::int as stock
  from public.products p left join public.stock_moves m on m.product_id = p.id
  group by p.id, p.gym_id;

create trigger trg_products_updated before update on public.products for each row execute function public.tg_set_updated_at();
create trigger trg_stock_moves_immutable before update on public.stock_moves for each row execute function public.tg_immutable_row();
do $$ declare t text; begin
  foreach t in array array['products','stock_moves'] loop
    execute format('create trigger trg_audit_%1$s after insert or update or delete on public.%1$s for each row execute function public.tg_audit()', t);
    execute format('create trigger trg_nodelete_%1$s before delete on public.%1$s for each row execute function public.tg_block_delete()', t);
  end loop;
end $$;

alter table public.products enable row level security;
alter table public.stock_moves enable row level security;
create policy products_select on public.products for select to authenticated using (gym_id = private.my_gym_id());
create policy products_insert on public.products for insert to authenticated
  with check (gym_id = private.my_gym_id() and private.has_role(array['owner']::public.staff_role[]));
create policy products_update on public.products for update to authenticated
  using (gym_id = private.my_gym_id() and private.has_role(array['owner']::public.staff_role[])) with check (gym_id = private.my_gym_id());
create policy stock_moves_select on public.stock_moves for select to authenticated using (gym_id = private.my_gym_id());
-- stock_moves hanya ditulis lewat fungsi server (tidak ada policy insert)

grant select, insert, update on public.products to authenticated;
grant select on public.stock_moves, public.product_stock to authenticated;

-- PIN supervisor (owner/manager/supervisor) untuk persetujuan di kasir
create or replace function public.set_my_pin(p_pin text) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if private.my_role() not in ('owner','manager','supervisor') then raise exception 'Hanya owner, manager, atau supervisor yang punya PIN persetujuan.'; end if;
  if p_pin !~ '^[0-9]{4,6}$' then raise exception 'PIN harus 4–6 angka.'; end if;
  update public.staff set supervisor_pin_hash = extensions.crypt(p_pin, extensions.gen_salt('bf')) where id = private.my_staff_id();
  return true;
end $$;

-- Mengembalikan staf pemilik PIN (bukan diri sendiri), atau null
create or replace function private.approver_by_pin(p_pin text) returns uuid
language sql stable security definer set search_path = '' as $$
  select s.id from public.staff s
   where s.gym_id = private.my_gym_id() and s.is_active and s.role in ('owner','manager','supervisor')
     and s.supervisor_pin_hash is not null and s.supervisor_pin_hash = extensions.crypt(p_pin, s.supervisor_pin_hash)
     and s.id <> private.my_staff_id()
   limit 1
$$;

-- Checkout POS: stok dicek & dikurangi, diskon > 10% wajib PIN orang lain, satu transaksi + pembayaran
create or replace function public.pos_checkout(
  p_items jsonb, p_discount numeric, p_method public.payment_method,
  p_reference text default null, p_person_id uuid default null, p_pin text default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_shift uuid := private.open_shift_id(); v_sale uuid; v_gross numeric := 0; v_disc numeric := greatest(coalesce(p_discount,0),0);
  v_left numeric; v_line numeric; v_ld numeric; v_n int; v_i int := 0; v_approver uuid;
  it record; pr public.products; v_stock int;
begin
  if private.my_role() not in ('owner','manager','supervisor','cashier') then raise exception 'Peran Anda tidak bisa memakai kasir POS.'; end if;
  if v_shift is null then raise exception 'Buka shift kasir dulu.'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'Keranjang kosong.'; end if;

  -- validasi & hitung bruto (kunci baris produk agar stok tidak balapan)
  for it in select (e->>'product_id')::uuid as pid, (e->>'qty')::int as qty from jsonb_array_elements(p_items) e loop
    if it.qty is null or it.qty <= 0 then raise exception 'Jumlah barang tidak valid.'; end if;
    select * into pr from public.products where id = it.pid and gym_id = private.my_gym_id() for update;
    if pr.id is null or not pr.is_active then raise exception 'Produk tidak ditemukan atau tidak dijual.'; end if;
    select coalesce(sum(qty),0) into v_stock from public.stock_moves where product_id = pr.id;
    if v_stock < it.qty then raise exception 'Stok % tinggal %.', pr.name, v_stock; end if;
    v_gross := v_gross + pr.sell_price * it.qty;
  end loop;

  if v_disc > v_gross then raise exception 'Diskon melebihi total belanja.'; end if;
  if v_disc > v_gross * 0.10 then
    v_approver := private.approver_by_pin(coalesce(p_pin,''));
    if v_approver is null then raise exception 'Diskon di atas 10%% wajib PIN supervisor/manager/owner (bukan PIN Anda sendiri).'; end if;
  end if;

  insert into public.sales(gym_id, branch_id, shift_id, person_id, receipt_no, total, created_by)
  values (private.my_gym_id(), (select branch_id from public.shifts where id = v_shift), v_shift, p_person_id,
          'RF' || to_char(now() at time zone 'Asia/Jakarta', 'YYMMDD') || '-' || lpad(nextval('public.receipt_seq')::text, 5, '0'), 0, private.my_staff_id())
  returning id into v_sale;

  -- diskon dibagi proporsional ke tiap baris; sisa pembulatan ke baris terakhir
  v_left := v_disc; v_n := jsonb_array_length(p_items);
  for it in select (e->>'product_id')::uuid as pid, (e->>'qty')::int as qty from jsonb_array_elements(p_items) e loop
    v_i := v_i + 1;
    select * into pr from public.products where id = it.pid;
    v_line := pr.sell_price * it.qty;
    v_ld := case when v_i = v_n then v_left else round(v_disc * v_line / nullif(v_gross,0)) end;
    v_left := v_left - v_ld;
    insert into public.sale_items(gym_id, sale_id, item_type, department, description, qty, unit_price, discount, product_id)
    values (private.my_gym_id(), v_sale, 'produk', pr.category, pr.name, it.qty, pr.sell_price, v_ld, pr.id);
    insert into public.stock_moves(gym_id, product_id, qty, kind, sale_id, created_by)
    values (private.my_gym_id(), pr.id, -it.qty, 'jual', v_sale, private.my_staff_id());
  end loop;

  perform private.finish_sale(v_sale, v_gross - v_disc, p_method, p_reference);
  if v_approver is not null then
    insert into public.audit_log(gym_id, table_name, row_id, action, new_data, actor_user)
    values (private.my_gym_id(), 'sales', v_sale, 'DISKON_DISETUJUI', jsonb_build_object('diskon', v_disc, 'bruto', v_gross, 'disetujui_oleh', v_approver), auth.uid());
  end if;
  return jsonb_build_object('sale_id', v_sale, 'total', v_gross - v_disc, 'receipt_no', (select receipt_no from public.sales where id = v_sale));
end $$;

-- Opname: hitung fisik → selisih dicatat sebagai mutasi 'opname'
create or replace function public.stock_opname(p_counts jsonb, p_note text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare it record; v_stock int; v_diff int; v_out jsonb := '[]'::jsonb; pr public.products;
begin
  if private.my_role() not in ('owner','manager','supervisor','cashier') then raise exception 'Peran Anda tidak bisa opname.'; end if;
  for it in select (e->>'product_id')::uuid as pid, (e->>'counted')::int as counted from jsonb_array_elements(p_counts) e loop
    if it.counted is null or it.counted < 0 then continue; end if;
    select * into pr from public.products where id = it.pid and gym_id = private.my_gym_id() for update;
    if pr.id is null then continue; end if;
    select coalesce(sum(qty),0) into v_stock from public.stock_moves where product_id = pr.id;
    v_diff := it.counted - v_stock;
    if v_diff <> 0 then
      insert into public.stock_moves(gym_id, product_id, qty, kind, note, created_by)
      values (private.my_gym_id(), pr.id, v_diff, 'opname', coalesce(nullif(trim(p_note),''), 'opname harian'), private.my_staff_id());
      v_out := v_out || jsonb_build_object('name', pr.name, 'system', v_stock, 'counted', it.counted, 'diff', v_diff);
    end if;
  end loop;
  return v_out;
end $$;

-- Barang masuk (pembelian) — owner/manager/supervisor
create or replace function public.stock_receive(p_product_id uuid, p_qty int, p_note text default null) returns int
language plpgsql security definer set search_path = '' as $$
declare v_stock int;
begin
  if private.my_role() not in ('owner','manager','supervisor') then raise exception 'Hanya owner, manager, atau supervisor yang mencatat barang masuk.'; end if;
  if p_qty is null or p_qty <= 0 then raise exception 'Jumlah barang masuk harus lebih dari 0.'; end if;
  if not exists (select 1 from public.products where id = p_product_id and gym_id = private.my_gym_id()) then raise exception 'Produk tidak ditemukan.'; end if;
  insert into public.stock_moves(gym_id, product_id, qty, kind, note, created_by)
  values (private.my_gym_id(), p_product_id, p_qty, 'beli', nullif(trim(p_note),''), private.my_staff_id());
  select coalesce(sum(qty),0) into v_stock from public.stock_moves where product_id = p_product_id;
  return v_stock;
end $$;

-- Impor produk dari template Excel (owner): produk baru + stok awal; produk lama diperbarui harganya
create or replace function public.product_import(p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; v_id uuid; v_new int := 0; v_upd int := 0; v_existing uuid;
begin
  if private.my_role() <> 'owner' then raise exception 'Hanya owner yang bisa mengimpor produk.'; end if;
  for r in select * from jsonb_to_recordset(p_rows) as x(category text, sku text, name text, unit text, cost_price numeric, sell_price numeric, initial_stock int, min_stock int, is_active boolean) loop
    if coalesce(trim(r.name),'') = '' or coalesce(r.sell_price,0) <= 0 then continue; end if;
    select id into v_existing from public.products where gym_id = private.my_gym_id() and lower(trim(name)) = lower(trim(r.name));
    if v_existing is null then
      insert into public.products(gym_id, category, sku, name, unit, cost_price, sell_price, min_stock, is_active)
      values (private.my_gym_id(), coalesce(nullif(trim(r.category),''),'Lainnya'), nullif(trim(r.sku),''), trim(r.name), coalesce(nullif(trim(r.unit),''),'pcs'),
              coalesce(r.cost_price,0), r.sell_price, coalesce(r.min_stock,0), coalesce(r.is_active,true))
      returning id into v_id;
      if coalesce(r.initial_stock,0) > 0 then
        insert into public.stock_moves(gym_id, product_id, qty, kind, note, created_by)
        values (private.my_gym_id(), v_id, r.initial_stock, 'awal', 'impor template', private.my_staff_id());
      end if;
      v_new := v_new + 1;
    else
      update public.products set category = coalesce(nullif(trim(r.category),''), category), sku = coalesce(nullif(trim(r.sku),''), sku),
             unit = coalesce(nullif(trim(r.unit),''), unit), cost_price = coalesce(r.cost_price, cost_price), sell_price = r.sell_price,
             min_stock = coalesce(r.min_stock, min_stock), is_active = coalesce(r.is_active, is_active)
       where id = v_existing;
      v_upd := v_upd + 1;
    end if;
  end loop;
  return jsonb_build_object('baru', v_new, 'diperbarui', v_upd);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.set_my_pin(text)','public.pos_checkout(jsonb,numeric,public.payment_method,text,uuid,text)',
    'public.stock_opname(jsonb,text)','public.stock_receive(uuid,int,text)','public.product_import(jsonb)']
  loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
revoke execute on function private.approver_by_pin(text) from public, anon, authenticated;
