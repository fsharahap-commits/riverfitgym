"use client";
import { useCallback, useEffect, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import type { APkg, MPkg } from "@/lib/catalog";
import { errMsg, rp } from "@/lib/format";

const CATS = [["mem", "Membership basic (akses gym)"], ["pt", "Tambahan · Personal trainer"], ["kelas", "Tambahan · Kelas"], ["lain", "Biaya lain & harian"]] as const;
type Cat = (typeof CATS)[number][0];
const num = (v: string) => parseInt(v.replace(/\D/g, ""), 10) || 0;

export default function Paket() {
  const sb = createClient();
  const [m, setM] = useState<MPkg[]>([]);
  const [a, setA] = useState<APkg[]>([]);
  const [gym, setGym] = useState<string>("");
  const [edit, setEdit] = useState<{ key: string; val: string } | null>(null);
  const [nf, setNf] = useState({ cat: "mem" as Cat, name: "", months: "1", sessions: "8", classType: "Semua kelas", price: "", reg: "0", freeze: true });
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);

  const load = useCallback(async () => {
    const [{ data: who }, x, y] = await Promise.all([sb.rpc("app_whoami"), sb.from("membership_packages").select("*").order("duration_months"), sb.from("addon_packages").select("*").order("category").order("price")]);
    setGym(who?.gym_id); setM((x.data as MPkg[]) ?? []); setA((y.data as APkg[]) ?? []);
  }, [sb]);
  useEffect(() => { load(); }, [load]);

  const done = (error: unknown, text: string) => { if (error) setMsg({ ok: false, text: errMsg(error) }); else { setMsg({ ok: true, text }); setEdit(null); load(); } };

  async function add() {
    if (!nf.name.trim() || !num(nf.price)) return setMsg({ ok: false, text: "Isi nama dan harga." });
    if (nf.cat === "mem") {
      const { error } = await sb.from("membership_packages").insert({ gym_id: gym, name: nf.name.trim(), duration_months: num(nf.months), price: num(nf.price), registration_fee: num(nf.reg), allow_freeze: nf.freeze });
      return done(error, `Paket ${nf.name} ditambahkan.`);
    }
    const row = { gym_id: gym, category: nf.cat, name: nf.name.trim(), price: num(nf.price), allow_freeze: nf.freeze,
      duration_months: nf.cat === "lain" ? 0 : num(nf.months), sessions: nf.cat === "lain" ? null : num(nf.sessions), class_type: nf.cat === "kelas" ? nf.classType : null };
    const { error } = await sb.from("addon_packages").insert(row);
    done(error, `Paket ${nf.name} ditambahkan.`);
  }
  async function savePrice(table: "membership_packages" | "addon_packages", id: string, name: string) {
    const { error } = await sb.from(table).update({ price: num(edit!.val) }).eq("id", id);
    done(error, `Harga ${name} diubah. Transaksi lama tetap memakai harga lama.`);
  }
  async function toggle(table: "membership_packages" | "addon_packages", id: string, on: boolean, name: string) {
    const { error } = await sb.from(table).update({ is_active: !on }).eq("id", id);
    done(error, `${name} ${on ? "dinonaktifkan" : "dijual lagi"}.`);
  }

  const rows: { cat: Cat; table: "membership_packages" | "addon_packages"; id: string; name: string; detail: string; price: number; active: boolean }[] = [
    ...m.map((x) => ({ cat: "mem" as Cat, table: "membership_packages" as const, id: x.id, name: x.name, detail: `${x.duration_months} bulan · cuti ${x.allow_freeze ? "boleh" : "tidak"}${Number(x.registration_fee) ? ` · registrasi ${rp(x.registration_fee)}` : ""}`, price: x.price, active: x.is_active })),
    ...a.map((x) => ({ cat: x.category as Cat, table: "addon_packages" as const, id: x.id, name: x.name,
      detail: x.category === "pt" ? `${x.sessions} sesi · ${x.duration_months} bulan` : x.category === "kelas" ? `${x.sessions ? x.sessions + "x" : "Unlimited"} ${x.class_type}${x.duration_months ? ` · ${x.duration_months} bulan` : " · sekali datang"}` : "Sekali bayar",
      price: x.price, active: x.is_active })),
  ];

  return (
    <div className="flex flex-col gap-6 max-w-5xl">
      <section className="card flex flex-col gap-4">
        <h2 className="font-bold">Tambah paket</h2>
        <div className="grid gap-3 md:grid-cols-3">
          <label className="field">Kategori<select className="input" value={nf.cat} onChange={(e) => setNf({ ...nf, cat: e.target.value as Cat })}>{CATS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></label>
          <label className="field">Nama paket<input className="input" value={nf.name} onChange={(e) => setNf({ ...nf, name: e.target.value })} placeholder="mis. PT 3 bulan" /></label>
          <label className="field">Harga (Rp)<input className="input" inputMode="numeric" value={nf.price} onChange={(e) => setNf({ ...nf, price: e.target.value })} /></label>
          {nf.cat !== "lain" && <label className="field">Masa berlaku (bulan{nf.cat === "kelas" ? ", 0 = sekali datang" : ""})<input className="input" inputMode="numeric" value={nf.months} onChange={(e) => setNf({ ...nf, months: e.target.value })} /></label>}
          {(nf.cat === "pt" || nf.cat === "kelas") && <label className="field">{nf.cat === "pt" ? "Jumlah sesi" : "Jumlah kelas (0 = unlimited)"}<input className="input" inputMode="numeric" value={nf.sessions} onChange={(e) => setNf({ ...nf, sessions: e.target.value })} /></label>}
          {nf.cat === "kelas" && <label className="field">Berlaku untuk kelas<select className="input" value={nf.classType} onChange={(e) => setNf({ ...nf, classType: e.target.value })}>{["Semua kelas", "Zumba", "Yoga", "Pilates", "Spinning", "Body combat"].map((c) => <option key={c}>{c}</option>)}</select></label>}
          {nf.cat === "mem" && <label className="field">Biaya registrasi (Rp)<input className="input" inputMode="numeric" value={nf.reg} onChange={(e) => setNf({ ...nf, reg: e.target.value })} /></label>}
          {nf.cat !== "lain" && <label className="flex items-center gap-2 text-sm font-semibold"><input type="checkbox" checked={nf.freeze} onChange={(e) => setNf({ ...nf, freeze: e.target.checked })} /> {nf.cat === "mem" ? "Boleh cuti" : "Ikut diperpanjang saat cuti"}</label>}
        </div>
        <button className="btn btn-primary self-start" onClick={add}>Simpan paket</button>
        {msg && <div role="status" className={`rounded-xl px-4 py-3 font-semibold ${msg.ok ? "bg-emerald-100 text-emerald-900" : "bg-red-100 text-red-900"}`}>{msg.text}</div>}
      </section>
      {CATS.map(([cat, label]) => {
        const list = rows.filter((r) => r.cat === cat);
        if (!list.length) return null;
        return (
          <section key={cat} className="card overflow-x-auto">
            <h2 className="font-bold mb-2">{label}</h2>
            <table className="t">
              <thead><tr><th scope="col" style={{ width: "28%" }}>Paket</th><th scope="col">Isi</th><th scope="col" style={{ width: "20%" }}>Harga</th><th scope="col">Status</th><th scope="col"><span className="sr-only">Aksi</span></th></tr></thead>
              <tbody>{list.map((r) => {
                const k = r.table + r.id;
                return (
                  <tr key={r.id}>
                    <th scope="row">{r.name}</th><td>{r.detail}</td>
                    <td>{edit?.key === k ? (
                      <span className="flex gap-1"><input aria-label="Harga baru" className="input w-28 py-1" inputMode="numeric" value={edit.val} onChange={(e) => setEdit({ key: k, val: e.target.value })} /><button className="btn btn-primary py-1" onClick={() => savePrice(r.table, r.id, r.name)}>Simpan</button></span>
                    ) : rp(r.price)}</td>
                    <td><span className={`pill ${r.active ? "bg-emerald-100 text-emerald-900" : "bg-slate-200 text-slate-700"}`}>{r.active ? "Dijual" : "Nonaktif"}</span></td>
                    <td className="whitespace-nowrap">
                      <button className="text-sm font-semibold text-brand mr-3" onClick={() => setEdit({ key: k, val: String(r.price) })}>Ubah harga</button>
                      <button className="text-sm text-muted" onClick={() => toggle(r.table, r.id, r.active, r.name)}>{r.active ? "Nonaktifkan" : "Aktifkan"}</button>
                    </td>
                  </tr>
                );
              })}</tbody>
            </table>
          </section>
        );
      })}
      <p className="text-sm text-muted">Paket tidak bisa dihapus, hanya dinonaktifkan. Semua perubahan tercatat di audit log. Impor dari template Excel menyusul.</p>
    </div>
  );
}
