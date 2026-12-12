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
