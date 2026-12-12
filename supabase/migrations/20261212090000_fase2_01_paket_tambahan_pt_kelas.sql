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
