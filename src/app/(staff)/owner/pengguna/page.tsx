"use client";
import { useCallback, useEffect, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { ROLE_LABEL } from "@/lib/nav";
import type { Role } from "@/lib/who";
import { errMsg } from "@/lib/format";

type S = { id: string; full_name: string; email: string | null; role: Role; is_active: boolean; user_id: string | null };

export default function Pengguna() {
  const sb = createClient();
  const [list, setList] = useState<S[]>([]);
  const [nu, setNu] = useState({ name: "", email: "", role: "cashier" as Role, phone: "" });
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const load = useCallback(async () => { const { data } = await sb.from("staff").select("id, full_name, email, role, is_active, user_id").order("role").order("full_name"); setList((data as S[]) ?? []); }, [sb]);
  useEffect(() => { load(); }, [load]);

  async function invite() {
    const { error } = await sb.rpc("staff_invite", { p_full_name: nu.name, p_email: nu.email, p_role: nu.role, p_phone: nu.phone || null });
    if (error) return setMsg({ ok: false, text: errMsg(error) });
    setMsg({ ok: true, text: `${nu.name} ditambahkan. Minta ia buka aplikasi dan masuk dengan email ${nu.email} (link masuk dikirim ke email).` });
    setNu({ name: "", email: "", role: "cashier", phone: "" }); load();
  }
  async function toggle(s: S) {
    const { error } = await sb.from("staff").update({ is_active: !s.is_active }).eq("id", s.id);
    if (error) return setMsg({ ok: false, text: errMsg(error) });
    setMsg({ ok: true, text: `${s.full_name} ${s.is_active ? "dinonaktifkan — tidak bisa login lagi" : "diaktifkan"}.` }); load();
  }

  return (
    <div className="grid gap-6 lg:grid-cols-[1.4fr_1fr]">
      <section className="card overflow-x-auto">
        <table className="t">
          <thead><tr><th scope="col">Nama</th><th scope="col">Email</th><th scope="col">Peran</th><th scope="col">Status</th><th scope="col"><span className="sr-only">Aksi</span></th></tr></thead>
          <tbody>{list.map((s) => (
            <tr key={s.id}><th scope="row">{s.full_name}</th><td>{s.email}</td><td>{ROLE_LABEL[s.role]}</td>
              <td>{!s.is_active ? "Nonaktif" : s.user_id ? "Aktif" : "Menunggu login pertama"}</td>
              <td>{s.role !== "owner" && <button className="text-sm text-muted" onClick={() => toggle(s)}>{s.is_active ? "Nonaktifkan" : "Aktifkan"}</button>}</td></tr>
          ))}</tbody>
        </table>
      </section>
      <section className="card flex flex-col gap-3">
        <h2 className="font-bold">Tambah pengguna</h2>
        <label className="field">Nama<input className="input" value={nu.name} onChange={(e) => setNu({ ...nu, name: e.target.value })} /></label>
        <label className="field">Email (dipakai login)<input className="input" type="email" value={nu.email} onChange={(e) => setNu({ ...nu, email: e.target.value })} /></label>
        <label className="field">No. HP<input className="input" value={nu.phone} onChange={(e) => setNu({ ...nu, phone: e.target.value })} /></label>
        <label className="field">Peran<select className="input" value={nu.role} onChange={(e) => setNu({ ...nu, role: e.target.value as Role })}>
          {(["manager", "finance", "supervisor", "cashier", "trainer"] as Role[]).map((r) => <option key={r} value={r}>{ROLE_LABEL[r]}</option>)}
        </select></label>
        <button className="btn btn-primary" onClick={invite} disabled={!nu.name || !nu.email}>Tambah</button>
        {msg && <div role="status" className={`rounded-xl px-4 py-3 text-sm font-semibold ${msg.ok ? "bg-emerald-100 text-emerald-900" : "bg-red-100 text-red-900"}`}>{msg.text}</div>}
        <p className="text-xs text-muted">Hak tiap peran dijaga di database (RLS), bukan hanya di tampilan. Master data hanya bisa diubah owner.</p>
      </section>
    </div>
  );
}
