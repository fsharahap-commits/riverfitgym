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
