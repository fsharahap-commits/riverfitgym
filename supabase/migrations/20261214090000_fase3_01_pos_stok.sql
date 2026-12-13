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
