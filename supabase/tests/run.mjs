// Uji migrasi + aturan bisnis di Postgres lokal (PGlite), tanpa menyentuh Supabase. Jalankan: npm run test:db
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import fs from 'fs';
const db = new PGlite({ extensions: { pgcrypto } });
const stub = `
create schema extensions; create schema auth; create schema storage;
create role anon; create role authenticated;
create table auth.users(id uuid primary key, email text);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('test.uid', true),'')::uuid $$;
create function auth.jwt() returns jsonb language sql stable as $$ select jsonb_build_object('email', (select email from auth.users where id = auth.uid())) $$;
create table storage.buckets(id text primary key, name text, public boolean);
create table storage.objects(id uuid primary key default gen_random_uuid(), bucket_id text, name text);
create function storage.foldername(name text) returns text[] language sql as $$ select string_to_array(name,'/') $$;
`;
await db.exec(stub);
const dir = new URL('../migrations', import.meta.url).pathname;
for (const f of fs.readdirSync(dir).sort()) {
  try { await db.exec(fs.readFileSync(dir + '/' + f, 'utf8')); console.log('OK  ', f); }
  catch (e) { console.log('FAIL', f, e.message); process.exit(1); }
}
// Scenario tests
const U = { owner: '00000000-0000-0000-0000-00000000000a', kasir: '00000000-0000-0000-0000-00000000000b', coach: '00000000-0000-0000-0000-00000000000c', mem: '00000000-0000-0000-0000-00000000000d', mgr:'00000000-0000-0000-0000-00000000000e' };
await db.exec(`insert into auth.users values ('${U.owner}','ferry@riverfit.id'),('${U.kasir}','dewi@riverfit.id'),('${U.coach}','raka@riverfit.id'),('${U.mem}','rina@mail.com'),('${U.mgr}','hendra@riverfit.id');
grant usage on schema extensions to authenticated; -- meniru Supabase baru: izin tabel HARUS datang dari migrasi`);
const as = async (uid, sql, params=[]) => {
  await db.exec(`reset role; select set_config('test.uid','${uid}',false); set role authenticated;`);
  try { const r = await db.query(sql, params); return r.rows; } finally { await db.exec('reset role'); }
};
const t = async (label, fn, expectErr) => {
  try { const r = await fn(); console.log(expectErr ? 'BAD ' : 'PASS', label, expectErr ? '(seharusnya ditolak)' : '', JSON.stringify(r).slice(0,160)); }
  catch (e) { console.log(expectErr ? 'PASS' : 'BAD ', label, '->', e.message.slice(0,140)); }
};
await t('whoami sebelum setup', () => as(U.owner, `select public.app_whoami() w`));
await t('setup gym oleh owner', () => as(U.owner, `select public.app_setup_gym('River Fit','Karawaci','Ferry')`));
await t('setup kedua ditolak', () => as(U.kasir, `select public.app_setup_gym('X','Y','Z')`), true);
await t('owner undang kasir', () => as(U.owner, `select public.staff_invite('Dewi','dewi@riverfit.id','cashier')`));
await t('owner undang coach', () => as(U.owner, `select public.staff_invite('Coach Raka','raka@riverfit.id','trainer')`));
await t('owner undang manager', () => as(U.owner, `select public.staff_invite('Hendra','hendra@riverfit.id','manager')`));
await t('kasir undang orang ditolak', () => as(U.kasir, `select public.staff_invite('X','x@x.id','cashier')`), true);
await t('kasir login tertaut', () => as(U.kasir, `select public.app_whoami()->>'role' r`));
await t('coach login tertaut', () => as(U.coach, `select public.app_whoami()->>'role' r`));
await t('manager login tertaut', () => as(U.mgr, `select public.app_whoami()->>'role' r`));
await t('owner tambah paket membership', () => as(U.owner, `insert into membership_packages(gym_id,name,duration_months,price,registration_fee,allow_freeze) values (private.my_gym_id(),'Membership 1 bulan',1,350000,100000,false),(private.my_gym_id(),'Membership 3 bulan',3,900000,100000,true) returning name`));
await t('manager tambah paket ditolak RLS', () => as(U.mgr, `insert into membership_packages(gym_id,name,duration_months,price) values (private.my_gym_id(),'Coba',1,1) returning name`), true);
await t('owner tambah paket PT', () => as(U.owner, `insert into addon_packages(gym_id,category,name,duration_months,sessions,price) values (private.my_gym_id(),'pt','PT 1 bulan',1,8,1200000),(private.my_gym_id(),'pt','PT 3 bulan',3,24,3300000) returning name`));
await t('daftar member tanpa shift ditolak', () => as(U.kasir, `select public.register_member('Rina','0812001','rina@mail.com','Jl A','g/rina.jpg',(select id from membership_packages where duration_months=1),'tunai')`), true);
await t('kasir buka shift', () => as(U.kasir, `select public.shift_open(200000)`));
await t('daftar member 1 bln + PT 3 bln ditolak (aturan 3)', () => as(U.kasir, `select public.register_member('Rina','0812001','rina@mail.com','Jl A','g/rina.jpg',(select id from membership_packages where duration_months=1),'tunai',null,(select id from addon_packages where name='PT 3 bulan'),(select id from staff where role='trainer'))`), true);
await t('daftar member 3 bln + PT 1 bln', () => as(U.kasir, `select public.register_member('Rina','0812001','rina@mail.com','Jl A','g/rina.jpg',(select id from membership_packages where duration_months=3),'tunai',null,(select id from addon_packages where name='PT 1 bulan'),(select id from staff where role='trainer'))`));
await t('total & item transaksi', () => as(U.owner, `select s.total, (select count(*) from sale_items i where i.sale_id=s.id) items, (select status from payments p where p.sale_id=s.id) pay from sales s`));
await t('HP dobel ditolak', () => as(U.kasir, `select public.register_member('Rina2','0812001','r2@mail.com','Jl A','g/x.jpg',(select id from membership_packages where duration_months=1),'tunai')`), true);
await t('PT mulai 40 hari lagi ditolak (aturan 2)', () => as(U.kasir, `select public.sell_addon((select id from persons limit 1),(select id from addon_packages where name='PT 1 bulan'),(select id from staff where role='trainer'), private.today_jkt()+40,'tunai')`), true);
await t('PT tanpa trainer ditolak', () => as(U.kasir, `select public.sell_addon((select id from persons limit 1),(select id from addon_packages where name='PT 1 bulan'),null, null,'tunai')`), true);
await t('PT 3 bln + perpanjang membership 1 bln', () => as(U.kasir, `select public.sell_addon((select id from persons limit 1),(select id from addon_packages where name='PT 3 bulan'),(select id from staff where role='trainer'), null,'qris_statis','ref1',(select id from membership_packages where duration_months=1))`));
await t('member login tertaut + QR', () => as(U.mem, `select public.app_whoami()->>'kind' k, public.member_qr_token()->>'token' tok`));
const tok = (await as(U.mem, `select public.member_qr_token()->>'token' t`))[0].t;
await t('kasir pratinjau QR', () => as(U.kasir, `select public.checkin_preview($1)->>'full_name' n`, [tok]));
await t('QR palsu ditolak', () => as(U.kasir, `select public.checkin_preview($1)`, [tok.slice(0,-2)+'00']), true);
await t('check-in', () => as(U.kasir, `select public.checkin_confirm($1)`, [tok]));
await t('check-in ganda ditolak (anti-passback)', () => as(U.kasir, `select public.checkin_confirm($1)`, [tok]), true);
await t('member check-out sendiri', () => as(U.mem, `select public.checkout_self()`));
await t('member konfirmasi sesi PT', () => as(U.mem, `select public.member_confirm_pt_session((select id from addon_subscriptions where person_id=private.my_person_id() and status='aktif' order by created_at limit 1))`));
await t('member hanya lihat dirinya', () => as(U.mem, `select count(*) from persons`));
await t('member baca paket tambahannya', () => as(U.mem, `select package_name_snapshot, sessions_total-sessions_used sisa, end_date from addon_subscriptions`));
await t('ubah nominal pembayaran ditolak', () => as(U.owner, `update payments set amount=1 returning id`), true);
await t('hapus member ditolak', () => as(U.owner, `delete from persons returning id`), true);
await t('manager perpanjang PT ditolak (khusus owner)', () => as(U.mgr, `insert into addon_extensions(gym_id,subscription_id,days,reason,approved_by) values (private.my_gym_id(),(select id from addon_subscriptions limit 1),7,'sakit tipes surat dokter',private.my_staff_id()) returning id`), true);
await t('owner perpanjang PT dalam masa membership', () => as(U.owner, `insert into addon_extensions(gym_id,subscription_id,days,reason,approved_by) values (private.my_gym_id(),(select id from addon_subscriptions where package_name_snapshot='PT 1 bulan'),7,'sakit tipes, surat dokter',private.my_staff_id()) returning id`));
// ===== POS + stok =====
await t('owner impor produk', () => as(U.owner, `select public.product_import('[{"category":"Minuman","sku":"MNM-001","name":"Air mineral 600 ml","unit":"botol","cost_price":3000,"sell_price":6000,"initial_stock":10,"min_stock":3},{"category":"Suplemen","name":"Whey sachet","cost_price":15000,"sell_price":25000,"initial_stock":5}]'::jsonb)`));
await t('impor ulang memperbarui harga, tidak dobel', () => as(U.owner, `select public.product_import('[{"name":"Air mineral 600 ml","sell_price":7000}]'::jsonb)`));
await t('kasir tambah produk ditolak RLS', () => as(U.kasir, `insert into products(gym_id,category,name,sell_price) values (private.my_gym_id(),'X','Coba',1000) returning id`), true);
await t('kasir tulis mutasi stok langsung ditolak', () => as(U.kasir, `insert into stock_moves(gym_id,product_id,qty,kind) values (private.my_gym_id(),(select id from products limit 1),100,'beli') returning id`), true);
await t('kasir set PIN ditolak', () => as(U.kasir, `select public.set_my_pin('1234')`), true);
await t('owner set PIN', () => as(U.owner, `select public.set_my_pin('2468')`));
await t('POS jual 2 air + 1 whey', () => as(U.kasir, `select public.pos_checkout(jsonb_build_array(jsonb_build_object('product_id',(select id from products where name like 'Air%'),'qty',2),jsonb_build_object('product_id',(select id from products where name like 'Whey%'),'qty',1)),0,'tunai')`));
await t('stok berkurang (air 8, whey 4)', () => as(U.kasir, `select p.name, s.stock from products p join product_stock s on s.product_id=p.id order by p.name`));
await t('POS melebihi stok ditolak', () => as(U.kasir, `select public.pos_checkout(jsonb_build_array(jsonb_build_object('product_id',(select id from products where name like 'Whey%'),'qty',9)),0,'tunai')`), true);
await t('diskon 50% tanpa PIN ditolak', () => as(U.kasir, `select public.pos_checkout(jsonb_build_array(jsonb_build_object('product_id',(select id from products where name like 'Air%'),'qty',2)),7000,'tunai')`), true);
await t('diskon 50% PIN salah ditolak', () => as(U.kasir, `select public.pos_checkout(jsonb_build_array(jsonb_build_object('product_id',(select id from products where name like 'Air%'),'qty',2)),7000,'tunai',null,null,'1111')`), true);
await t('diskon 50% dengan PIN owner', () => as(U.kasir, `select public.pos_checkout(jsonb_build_array(jsonb_build_object('product_id',(select id from products where name like 'Air%'),'qty',2)),7000,'qris_statis','ref-q',null,'2468')`));
await t('owner pakai PIN sendiri ditolak', () => as(U.owner, `select public.shift_open(0)`).then(() => as(U.owner, `select public.pos_checkout(jsonb_build_array(jsonb_build_object('product_id',(select id from products where name like 'Air%'),'qty',2)),7000,'tunai',null,null,'2468')`)), true);
await t('diskon tercatat di audit', () => as(U.owner, `select count(*) from audit_log where action='DISKON_DISETUJUI'`));
await t('opname: air dihitung 5 (sistem 6)', () => as(U.kasir, `select public.stock_opname(jsonb_build_array(jsonb_build_object('product_id',(select id from products where name like 'Air%'),'counted',5)),'cek sore')`));
await t('kasir barang masuk ditolak', () => as(U.kasir, `select public.stock_receive((select id from products limit 1),10)`), true);
await t('owner barang masuk 24', () => as(U.owner, `select public.stock_receive((select id from products where name like 'Air%'),24,'beli grosir')`));
await t('tutup shift', () => as(U.kasir, `select public.shift_close(1250000,'aman')`));
await t('rahasia QR tidak terbaca', () => as(U.owner, `select * from person_secrets`), true);
await t('audit log tercatat', () => as(U.owner, `select count(*) from audit_log`));
