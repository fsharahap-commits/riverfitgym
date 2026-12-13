"use client";
import Link from "next/link";
import { useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { errMsg } from "@/lib/format";

export default function Akun() {
  const [p1, setP1] = useState("");
  const [p2, setP2] = useState("");
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  async function save(e: React.FormEvent) {
    e.preventDefault();
    if (p1.length < 8) return setMsg({ ok: false, text: "Kata sandi minimal 8 karakter." });
    if (p1 !== p2) return setMsg({ ok: false, text: "Kedua kata sandi tidak sama." });
    const { error } = await createClient().auth.updateUser({ password: p1 });
    if (error) return setMsg({ ok: false, text: errMsg(error) });
    setP1(""); setP2("");
    setMsg({ ok: true, text: "Kata sandi tersimpan. Berikutnya bisa masuk dengan email + kata sandi, tanpa menunggu email." });
  }
  return (
    <main className="min-h-screen band flex items-center justify-center p-6">
      <form onSubmit={save} className="card w-full max-w-md flex flex-col gap-3">
        <h1 className="text-xl font-bold">Buat / ganti kata sandi</h1>
        <label className="field">Kata sandi baru<input className="input" type="password" autoComplete="new-password" value={p1} onChange={(e) => setP1(e.target.value)} /></label>
        <label className="field">Ulangi kata sandi<input className="input" type="password" autoComplete="new-password" value={p2} onChange={(e) => setP2(e.target.value)} /></label>
        <button className="btn btn-primary">Simpan kata sandi</button>
        {msg && <div role="status" className={`rounded-xl px-3 py-2 text-sm font-semibold ${msg.ok ? "bg-emerald-100 text-emerald-900" : "bg-red-100 text-red-900"}`}>{msg.text}</div>}
        <Link href="/" className="text-sm text-brand font-semibold">Kembali ke aplikasi</Link>
      </form>
    </main>
  );
}
