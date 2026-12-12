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
