# River Fit — aplikasi membership, kasir, dan PT

Satu aplikasi Next.js untuk semua peran. Web dan mobile memakai kode dan database yang sama (Supabase), jadi datanya otomatis terhubung:

| Peran | Halaman | Perangkat |
|---|---|---|
| Owner / admin | `/owner` — dashboard, transaksi, pengguna & hak akses, paket & harga, member | Web |
| Finance | `/owner` — dashboard dan transaksi saja | Web |
| Manager | `/manager` — klien PT & kelas, jual PT & kelas | Web |
| Supervisor, kasir | `/kasir` — dashboard, check-in QR, member baru, jual PT & kelas, kasir POS, opname stok, shift & kas | Web (tablet/PC meja depan) |
| Coach / PT | `/coach` — klien, sisa sesi, WhatsApp klien | HP (PWA) |
| Member | `/member` — QR masuk dinamis, check-out mandiri, konfirmasi sesi PT, membership | HP (PWA) |

Setelah login, aplikasi otomatis membuka halaman sesuai peran. Aturan bisnis dan anti-fraud dijaga di **database** (RLS + trigger + fungsi server), bukan hanya di tampilan.

## Pasang pertama kali

### 1. Database Supabase
Supabase → **SQL Editor** → tempel isi `supabase/setup_all.sql` → **Run**. Jalankan sekali saja di project yang masih kosong.
Atau dengan Supabase CLI: `supabase link --project-ref <ref>` lalu `supabase db push` (membaca `supabase/migrations/`).

### 2. Login email
Supabase → **Authentication → URL Configuration**:
- Site URL: alamat aplikasi (mis. `https://riverfitgym.vercel.app`)
- Redirect URLs: tambahkan `https://riverfitgym.vercel.app/auth/callback` dan `http://localhost:3000/auth/callback`

Email bawaan Supabase dibatasi beberapa email per jam. Sebelum dipakai banyak orang, pasang SMTP sendiri di **Authentication → SMTP Settings**.

### 3. Variabel lingkungan
Salin `.env.example` menjadi `.env.local`, lalu isi `NEXT_PUBLIC_SUPABASE_ANON_KEY` dari **Project Settings → API Keys**. Di Vercel, isi dua variabel yang sama di **Settings → Environment Variables**.

### 4. Jalankan
```bash
npm install
npm run dev        # http://localhost:3000
```
Deploy: import repo ini di Vercel (framework Next.js terdeteksi otomatis), isi env, lalu Deploy.

### 5. Owner pertama
Buka aplikasi → masukkan email owner → buka link di email → halaman **Setup pertama** → isi nama gym. Akun itu menjadi owner. Setup hanya bisa dilakukan sekali.
Setelah itu owner menambah staf di **Pengguna & hak akses**. Staf cukup masuk dengan email yang didaftarkan. Member bisa login dengan email yang diisi kasir saat pendaftaran.

### 6. Pasang di HP (member & coach)
Buka alamat aplikasi di HP → Chrome: menu ⋮ → *Install app*; Safari: Share → *Add to Home Screen*.

## Uji database tanpa Supabase
```bash
npm run test:db
```
Menjalankan semua migrasi di Postgres lokal (PGlite), lalu menguji 36 skenario: setup owner, hak akses per peran, daftar member, aturan PT 1–5, QR palsu, anti-passback, pembayaran terkunci, tutup shift, dan audit log.

## Struktur
- `supabase/migrations/` — skema, pengaman anti-fraud, RLS, aturan PT/kelas, fungsi server (urut waktu)
- `src/app/(staff)/` — layar staf (kasir, manager, owner) dengan sidebar per peran
- `src/app/member`, `src/app/coach` — aplikasi mobile
- `src/lib/who.ts` — deteksi peran & pengalihan halaman

## Sudah berjalan (fase 1)
Login per peran, setup owner, pengguna & hak akses, paket & harga (membership basic dipisah dari PT/kelas), daftar member baru dengan foto + PT/kelas opsional, jual PT/kelas dengan perpanjangan membership otomatis, check-in QR dinamis 30 detik + cocokkan wajah, check-out mandiri / dibantu, shift kas dengan blind closing, dashboard owner, daftar transaksi & member, aplikasi member & coach.

## Sudah berjalan (fase 2a)
Kasir POS (stok tidak bisa minus, diskon >10% wajib PIN orang lain), opname stok, barang masuk, produk & stok owner + impor template Excel, PIN persetujuan di menu Kata sandi.

## Berikutnya (fase 2, sudah ada di prototipe)
Trial, WA klik, waiver digital, lapor kerusakan + vendor, persetujuan perubahan data, jadwal kelas & booking, komisi/insentif per sesi, promo, cuti/transfer/refund, verifikasi mutasi bank, laporan & ekspor, reset data & go-live, tema gelap & bahasa EN/ID di semua layar, mode offline.
