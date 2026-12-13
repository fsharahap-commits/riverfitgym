"use client";
import readExcelFile from "read-excel-file/browser";
import { useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { useProducts } from "@/lib/products";
import { errMsg, rp } from "@/lib/format";

type Row = { category: string; sku: string; name: string; unit: string; cost_price: number; sell_price: number; initial_stock: number; min_stock: number; is_active: boolean };
const num = (v: unknown) => (typeof v === "number" ? v : parseInt(String(v ?? "").replace(/\D/g, ""), 10) || 0);
const str = (v: unknown) => (v == null ? "" : String(v).trim());

export default function Produk() {
  const sb = createClient();
  const { list, loaded, reload } = useProducts(false);
  const [nf, setNf] = useState({ category: "Minuman", sku: "", name: "", unit: "pcs", cost: "", price: "", stock: "", min: "" });
  const [edit, setEdit] = useState<{ id: string; val: string } | null>(null);
  const [recv, setRecv] = useState<{ id: string; val: string } | null>(null);
  const [preview, setPreview] = useState<Row[] | null>(null);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const done = (error: unknown, text: string) => { if (error) setMsg({ ok: false, text: errMsg(error) }); else { setMsg({ ok: true, text }); setEdit(null); setRecv(null); reload(); } };

  async function add() {
    if (!nf.name.trim() || !num(nf.price)) return setMsg({ ok: false, text: "Isi nama dan harga jual." });
    const { data, error } = await sb.rpc("product_import", { p_rows: [{ category: nf.category, sku: nf.sku, name: nf.name, unit: nf.unit, cost_price: num(nf.cost), sell_price: num(nf.price), initial_stock: num(nf.stock), min_stock: num(nf.min), is_active: true }] });
    if (!error && data?.diperbarui) return done(null, `${nf.name} sudah ada — harganya diperbarui (stok awal tidak ditambahkan).`);
    done(error, `${nf.name} ditambahkan.`);
    if (!error) setNf({ ...nf, sku: "", name: "", cost: "", price: "", stock: "", min: "" });
  }

  async function readFile(f: File) {
    setMsg(null);
    try {
      const sheets = await readExcelFile(f);
      const sh = sheets.find((s) => s.sheet === "Produk");
      if (!sh) throw new Error("Sheet \"Produk\" tidak ditemukan. Pakai template impor River Fit.");
      const rows = sh.data.slice(4)
        .filter((r) => str(r[2]) && !str(r[9]).toUpperCase().includes("CONTOH"))
        .map((r) => ({ category: str(r[0]), sku: str(r[1]), name: str(r[2]), unit: str(r[3]) || "pcs", cost_price: num(r[4]), sell_price: num(r[5]), initial_stock: num(r[6]), min_stock: num(r[7]), is_active: str(r[8]) !== "Nonaktif" }));
      if (!rows.length) throw new Error("Tidak ada baris produk (baris CONTOH dilewati).");
      setPreview(rows);
    } catch (e) { setMsg({ ok: false, text: errMsg(e) }); }
  }
  async function doImport() {
    const bad = preview!.filter((r) => r.sell_price <= 0);
    if (bad.length) return setMsg({ ok: false, text: `${bad.length} baris tanpa harga jual: ${bad.map((b) => b.name).join(", ")}` });
    const { data, error } = await sb.rpc("product_import", { p_rows: preview });
    if (!error) setPreview(null);
    done(error, `Impor selesai: ${data?.baru ?? 0} produk baru, ${data?.diperbarui ?? 0} diperbarui.`);
  }

  return (
    <div className="flex flex-col gap-6">
      <div className="grid gap-6 lg:grid-cols-2">
        <section className="card flex flex-col gap-3">
          <h2 className="font-bold">Tambah produk</h2>
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="field">Kategori<select className="input" value={nf.category} onChange={(e) => setNf({ ...nf, category: e.target.value })}>{["Minuman", "Makanan sehat", "Suplemen", "Merchandise", "Perlengkapan gym"].map((c) => <option key={c}>{c}</option>)}</select></label>
            <label className="field">Nama produk<input className="input" value={nf.name} onChange={(e) => setNf({ ...nf, name: e.target.value })} /></label>
            <label className="field">Kode / SKU (opsional)<input className="input" value={nf.sku} onChange={(e) => setNf({ ...nf, sku: e.target.value })} /></label>
            <label className="field">Satuan<input className="input" value={nf.unit} onChange={(e) => setNf({ ...nf, unit: e.target.value })} /></label>
            <label className="field">Harga beli (Rp)<input className="input" inputMode="numeric" value={nf.cost} onChange={(e) => setNf({ ...nf, cost: e.target.value })} /></label>
            <label className="field">Harga jual (Rp)<input className="input" inputMode="numeric" value={nf.price} onChange={(e) => setNf({ ...nf, price: e.target.value })} /></label>
            <label className="field">Stok awal<input className="input" inputMode="numeric" value={nf.stock} onChange={(e) => setNf({ ...nf, stock: e.target.value })} /></label>
            <label className="field">Stok minimum<input className="input" inputMode="numeric" value={nf.min} onChange={(e) => setNf({ ...nf, min: e.target.value })} /></label>
          </div>
          <button className="btn btn-primary self-start" onClick={add}>Simpan produk</button>
        </section>
        <section className="card flex flex-col gap-3">
          <h2 className="font-bold">Impor dari template Excel</h2>
          <p className="text-sm text-muted">Pakai file <b>Template Impor River Fit.xlsx</b>, sheet <b>Produk</b>. Produk baru masuk dengan stok awal; nama yang sudah ada hanya diperbarui harganya.</p>
          <input type="file" accept=".xlsx" onChange={(e) => e.target.files?.[0] && readFile(e.target.files[0])} />
          {preview && (
            <>
              <div className="max-h-64 overflow-auto rounded-xl border border-line">
                <table className="t"><thead><tr><th scope="col">Produk</th><th scope="col">Kategori</th><th scope="col">Jual</th><th scope="col">Stok awal</th></tr></thead>
                  <tbody>{preview.map((r) => <tr key={r.name}><th scope="row">{r.name}</th><td>{r.category}</td><td>{rp(r.sell_price)}</td><td>{r.initial_stock}</td></tr>)}</tbody></table>
              </div>
              <div className="flex gap-2"><button className="btn btn-primary" onClick={doImport}>Impor {preview.length} produk</button><button className="btn btn-ghost" onClick={() => setPreview(null)}>Batal</button></div>
            </>
          )}
        </section>
      </div>
      {msg && <div role="status" className={`rounded-xl px-4 py-3 font-semibold ${msg.ok ? "bg-emerald-100 text-emerald-900" : "bg-red-100 text-red-900"}`}>{msg.text}</div>}
      <section className="card overflow-x-auto">
        {!loaded ? <p className="text-muted">Memuat…</p> : (
          <table className="t">
            <thead><tr><th scope="col">Produk</th><th scope="col">Kategori</th><th scope="col">Beli</th><th scope="col">Jual</th><th scope="col">Stok</th><th scope="col">Status</th><th scope="col"><span className="sr-only">Aksi</span></th></tr></thead>
            <tbody>{list.map((p) => (
              <tr key={p.id}>
                <th scope="row">{p.name}{p.sku ? <div className="text-xs font-normal text-muted">{p.sku}</div> : null}</th>
                <td>{p.category}</td><td>{rp(p.cost_price)}</td>
                <td>{edit?.id === p.id ? <span className="flex gap-1"><input aria-label="Harga jual baru" className="input w-24 py-1" inputMode="numeric" value={edit.val} onChange={(e) => setEdit({ id: p.id, val: e.target.value })} /><button className="btn btn-primary py-1" onClick={async () => { const { error } = await sb.from("products").update({ sell_price: num(edit.val) }).eq("id", p.id); done(error, `Harga ${p.name} diubah.`); }}>Simpan</button></span> : rp(p.sell_price)}</td>
                <td className={p.stock <= p.min_stock ? "font-bold text-red-700" : ""}>{p.stock} {p.unit}{p.stock <= p.min_stock ? " · menipis" : ""}</td>
                <td>{p.is_active ? "Dijual" : "Nonaktif"}</td>
                <td className="whitespace-nowrap text-sm">
                  {recv?.id === p.id ? (
                    <span className="flex gap-1"><input aria-label="Jumlah barang masuk" className="input w-20 py-1" inputMode="numeric" value={recv.val} onChange={(e) => setRecv({ id: p.id, val: e.target.value })} /><button className="btn btn-primary py-1" onClick={async () => { const { error } = await sb.rpc("stock_receive", { p_product_id: p.id, p_qty: num(recv.val), p_note: "barang masuk" }); done(error, `Stok ${p.name} bertambah ${num(recv.val)}.`); }}>Catat</button></span>
                  ) : (
                    <>
                      <button className="mr-3 font-semibold text-brand" onClick={() => setRecv({ id: p.id, val: "" })}>Barang masuk</button>
                      <button className="mr-3 font-semibold text-brand" onClick={() => setEdit({ id: p.id, val: String(p.sell_price) })}>Ubah harga</button>
                      <button className="text-muted" onClick={async () => { const { error } = await sb.from("products").update({ is_active: !p.is_active }).eq("id", p.id); done(error, `${p.name} ${p.is_active ? "dinonaktifkan" : "dijual lagi"}.`); }}>{p.is_active ? "Nonaktifkan" : "Aktifkan"}</button>
                    </>
                  )}
                </td>
              </tr>
            ))}
              {!list.length && <tr><td colSpan={7} className="text-muted">Belum ada produk.</td></tr>}
            </tbody>
          </table>
        )}
      </section>
      <p className="text-sm text-muted">Stok dihitung dari mutasi (awal, barang masuk, penjualan, opname) dan tidak bisa diedit langsung. Produk tidak bisa dihapus, hanya dinonaktifkan.</p>
    </div>
  );
}
