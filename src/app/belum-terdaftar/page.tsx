import SignOut from "@/components/SignOut";
import { getWho } from "@/lib/who";

export default async function NotRegistered() {
  const who = await getWho();
  if (who.kind === "none" && who.error) {
    return (
      <main className="min-h-screen band flex items-center justify-center p-6">
        <div className="card max-w-md flex flex-col gap-3">
          <h1 className="text-xl font-bold">Login berhasil, tapi data akun gagal dibaca</h1>
          <p className="text-sm text-muted">Database menolak permintaan. Kirim teks berikut ke pengembang:</p>
          <code className="rounded-lg bg-soft p-3 text-sm">{who.error}</code>
          <SignOut />
        </div>
      </main>
    );
  }
  return (
    <main className="min-h-screen band flex items-center justify-center p-6">
      <div className="card max-w-md flex flex-col gap-3">
        <h1 className="text-xl font-bold">Akun belum terdaftar</h1>
        <p className="text-sm text-muted">
          Email {who.kind === "none" && who.email ? <b>{who.email}</b> : "ini"} belum terdaftar sebagai staf atau member River Fit.
          Staf: minta owner menambahkan email Anda di menu Pengguna. Member: pastikan email sama dengan yang diisi saat pendaftaran di kasir.
        </p>
        <SignOut />
      </div>
    </main>
  );
}
