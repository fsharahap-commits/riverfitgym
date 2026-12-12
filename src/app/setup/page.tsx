"use client";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";
import { errMsg } from "@/lib/format";

export default function Setup() {
  const router = useRouter();
  const [f, setF] = useState({ gym: "River Fit", branch: "Cabang utama", owner: "" });
  const [err, setErr] = useState("");
  const [busy, setBusy] = useState(false);
  async function go(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setErr("");
    const { error } = await createClient().rpc("app_setup_gym", { p_gym_name: f.gym, p_branch_name: f.branch, p_owner_name: f.owner });
    setBusy(false);
    if (error) return setErr(errMsg(error));
    router.replace("/owner");
    router.refresh();
  }
  return (
    <main className="min-h-screen band flex items-center justify-center p-6">
      <form onSubmit={go} className="card w-full max-w-md flex flex-col gap-4">
        <h1 className="text-xl font-bold">Setup pertama River Fit</h1>
        <p className="text-sm text-muted">Hanya bisa dilakukan sekali. Akun yang sedang login akan menjadi <b>owner</b> dengan akses penuh.</p>
        {(["gym", "branch", "owner"] as const).map((k) => (
          <label key={k} className="field">
            {{ gym: "Nama gym", branch: "Nama cabang", owner: "Nama owner" }[k]}
            <input className="input" required value={f[k]} onChange={(e) => setF({ ...f, [k]: e.target.value })} />
          </label>
        ))}
        {err && <div role="alert" className="rounded-xl bg-red-100 px-3 py-2 text-sm font-semibold text-red-900">{err}</div>}
        <button className="btn btn-primary" disabled={busy}>{busy ? "Menyimpan…" : "Buat gym & jadikan saya owner"}</button>
      </form>
    </main>
  );
}
