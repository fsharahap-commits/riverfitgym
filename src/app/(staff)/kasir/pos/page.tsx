"use client";
import Link from "next/link";
import { useMemo, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { METHODS } from "@/lib/catalog";
import { useProducts } from "@/lib/products";
import { errMsg, rp } from "@/lib/format";

export default function Pos() {
  const { list, loaded, reload } = useProducts();
  const [cat, setCat] = useState("Semua");
  const [q, setQ] = useState("");
  const [cart, setCart] = useState<Record<string, number>>({});
  const [disc, setDisc] = useState("");
  const [pin, setPin] = useState("");
  const [method, setMethod] = useState("tunai");
  const [ref, setRef] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);

  const cats = useMemo(() => ["Semua", ...Array.from(new Set(list.map((p) => p.category)))], [list]);
  const shown = list.filter((p) => (cat === "Semua" || p.category === cat) && (!q || `${p.name} ${p.sku ?? ""}`.toLowerCase().includes(q.toLowerCase())));
  const lines = Object.entries(cart).map(([id, qty]) => ({ p: list.find((x) => x.id === id)!, qty })).filter((l) => l.p);
  const gross = lines.reduce((a, l) => a + Number(l.p.sell_price) * l.qty, 0);
  const d = Math.min(Number(disc.replace(/\D/g, "")) || 0, gross);
  const needPin = d > gross * 0.1;
  const total = gross - d;

  const add = (id: string, n = 1) => setCart((c) => {
    const p = list.find((x) => x.id === id)!;
    const next = Math.max(0, Math.min((c[id] ?? 0) + n, p.stock));
    const o = { ...c }; if (next === 0) delete o[id]; else o[id] = next; return o;
  });

  async function pay() {
    if (!lines.length) return;
    if (needPin && !pin) return setMsg({ ok: false, text: "Diskon di atas 10% butuh PIN supervisor/manager/owner." });
    if (method !== "tunai" && !ref.trim()) return setMsg({ ok: false, text: "Isi referensi pembayaran non-tunai." });
    setBusy(true); setMsg(null);
    const { data, error } = await createClient().rpc("pos_checkout", {
      p_items: lines.map((l) => ({ product_id: l.p.id, qty: l.qty })), p_discount: d, p_method: method,
      p_reference: ref || null, p_person_id: null, p_pin: needPin ? pin : null,
    });
    setBusy(false);
    if (error) return setMsg({ ok: false, text: errMsg(error) });
    setMsg({ ok: true, text: `Lunas · struk ${data.receipt_no} · ${rp(data.total)}` });
    setCart({}); setDisc(""); setPin(""); setRef(""); reload();
  }

  if (!loaded) return <p className="text-muted">Memuat produk…</p>;
  if (!list.length) return <div className="card">Belum ada produk. Owner menambahkan atau mengimpor produk di <b>Produk &amp; stok</b>.</div>;
  return (
    <div className="grid gap-6 xl:grid-cols-[1.5fr_1fr]">
      <section className="card flex flex-col gap-4">
        <div className="flex flex-wrap gap-2">
          {cats.map((c) => <button key={c} onClick={() => setCat(c)} className={`pill px-3 py-1.5 text-sm ${cat === c ? "bg-brand text-white" : "bg-soft text-ink"}`}>{c}</button>)}
          <input className="input ml-auto w-56 py-1.5" placeholder="Cari nama / kode…" value={q} onChange={(e) => setQ(e.target.value)} />
        </div>
        <div className="grid grid-cols-2 gap-3 md:grid-cols-3 2xl:grid-cols-4">
          {shown.map((p) => (
            <button key={p.id} disabled={p.stock <= 0} onClick={() => add(p.id)}
              className="flex flex-col gap-1 rounded-2xl border border-line p-3 text-left hover:border-brand disabled:opacity-50">
              <span className="text-xs text-muted">{p.category}</span>
              <b className="leading-tight">{p.name}</b>
              <span className="mt-auto flex items-baseline justify-between"><span className="font-semibold">{rp(p.sell_price)}</span>
                <span className={`text-xs ${p.stock <= p.min_stock ? "font-bold text-red-700" : "text-muted"}`}>stok {p.stock}</span></span>
            </button>
          ))}
        </div>
      </section>
      <section className="card flex flex-col gap-3 self-start">
        <h2 className="font-bold">Keranjang</h2>
        {!lines.length && <p className="text-sm text-muted">Ketuk produk untuk menambah.</p>}
        {lines.map(({ p, qty }) => (
          <div key={p.id} className="flex items-center gap-2 border-b border-line pb-2 text-sm">
            <div className="flex-1"><b>{p.name}</b><div className="text-muted">{rp(p.sell_price)} × {qty}</div></div>
            <button aria-label={`Kurangi ${p.name}`} className="btn btn-ghost px-3 py-1" onClick={() => add(p.id, -1)}>−</button>
            <button aria-label={`Tambah ${p.name}`} className="btn btn-ghost px-3 py-1" onClick={() => add(p.id, 1)}>+</button>
            <b className="w-24 text-right">{rp(Number(p.sell_price) * qty)}</b>
          </div>
        ))}
        <label className="field">Diskon (Rp)<input className="input" inputMode="numeric" value={disc} onChange={(e) => setDisc(e.target.value)} /></label>
        {needPin && <label className="field">PIN supervisor / manager / owner (diskon di atas 10%)<input className="input" type="password" inputMode="numeric" value={pin} onChange={(e) => setPin(e.target.value)} /></label>}
        <label className="field">Cara bayar<select className="input" value={method} onChange={(e) => setMethod(e.target.value)}>{METHODS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></label>
        {method !== "tunai" && <label className="field">Referensi pembayaran<input className="input" value={ref} onChange={(e) => setRef(e.target.value)} /></label>}
        <div className="flex justify-between text-sm"><span>Subtotal</span><span>{rp(gross)}</span></div>
        {d > 0 && <div className="flex justify-between text-sm"><span>Diskon</span><span>−{rp(d)}</span></div>}
        <div className="flex justify-between border-t border-line pt-2"><b>Total</b><b className="text-2xl">{rp(total)}</b></div>
        <button className="btn btn-primary" disabled={!lines.length || busy} onClick={pay}>{busy ? "Memproses…" : "Bayar"}</button>
        {msg && <div role="status" className={`rounded-xl px-4 py-3 font-semibold ${msg.ok ? "bg-emerald-100 text-emerald-900" : "bg-red-100 text-red-900"}`}>{msg.text}</div>}
        <Link href="/kasir/opname" className="text-sm font-semibold text-brand">Opname stok →</Link>
      </section>
    </div>
  );
}
