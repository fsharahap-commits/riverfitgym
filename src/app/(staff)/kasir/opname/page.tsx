"use client";
import { useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { useProducts } from "@/lib/products";
import { errMsg } from "@/lib/format";

type Diff = { name: string; system: number; counted: number; diff: number };

export default function Opname() {
  const { list, loaded, reload } = useProducts();
  const [counts, setCounts] = useState<Record<string, string>>({});
  const [note, setNote] = useState("");
  const [res, setRes] = useState<Diff[] | null>(null);
  const [err, setErr] = useState("");

  async function submit() {
    const items = Object.entries(counts).filter(([, v]) => v !== "").map(([id, v]) => ({ product_id: id, counted: Number(v) }));
    if (!items.length) return setErr("Isi minimal satu hasil hitung.");
    setErr("");
    const { data, error } = await createClient().rpc("stock_opname", { p_counts: items, p_note: note || null });
    if (error) return setErr(errMsg(error));
    setRes(data as Diff[]); setCounts({}); reload();
  }

  if (!loaded) return <p className="text-muted">Memuat…</p>;
  return (
    <div className="flex flex-col gap-6 max-w-4xl">
      <section className="card overflow-x-auto">
        <p className="mb-3 text-sm text-muted">Hitung fisik barang di rak, isi jumlahnya. Kosongkan yang tidak dihitung. Selisih tercatat atas nama Anda dan terlihat oleh owner.</p>
        <table className="t">
          <thead><tr><th scope="col">Produk</th><th scope="col">Kategori</th><th scope="col" style={{ width: "22%" }}>Hasil hitung</th></tr></thead>
          <tbody>{list.map((p) => (
            <tr key={p.id}><th scope="row">{p.name}</th><td>{p.category}</td>
              <td><input aria-label={`Hasil hitung ${p.name}`} className="input w-28 py-1" inputMode="numeric" value={counts[p.id] ?? ""} onChange={(e) => setCounts({ ...counts, [p.id]: e.target.value.replace(/\D/g, "") })} /></td></tr>
          ))}</tbody>
        </table>
        <div className="mt-4 flex flex-wrap gap-3">
          <input className="input flex-1" placeholder="Catatan (mis. opname tutup shift)" value={note} onChange={(e) => setNote(e.target.value)} />
          <button className="btn btn-primary" onClick={submit}>Simpan opname</button>
        </div>
        {err && <div role="alert" className="mt-3 rounded-xl bg-red-100 px-4 py-3 font-semibold text-red-900">{err}</div>}
      </section>
      {res && (
        <section className="card">
          <h2 className="mb-2 font-bold">Hasil opname</h2>
          {res.length === 0 ? <p className="text-sm text-emerald-800 font-semibold">Semua cocok dengan sistem.</p> : (
            <table className="t"><thead><tr><th scope="col">Produk</th><th scope="col">Sistem</th><th scope="col">Dihitung</th><th scope="col">Selisih</th></tr></thead>
              <tbody>{res.map((r) => <tr key={r.name}><th scope="row">{r.name}</th><td>{r.system}</td><td>{r.counted}</td><td className={r.diff < 0 ? "font-bold text-red-700" : "font-bold text-emerald-700"}>{r.diff > 0 ? "+" : ""}{r.diff}</td></tr>)}</tbody></table>
          )}
        </section>
      )}
    </div>
  );
}
