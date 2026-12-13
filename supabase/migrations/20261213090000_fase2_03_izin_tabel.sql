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
