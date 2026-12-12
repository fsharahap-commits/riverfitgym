"use client";
import { useEffect, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { addonLabel, METHODS, useCatalog } from "@/lib/catalog";
import { addDays, endAfterMonths, errMsg, rp, tgl, todayJkt } from "@/lib/format";

type P = { id: string; full_name: string; phone: string; status: string };
type M = { start_date: string; end_date: string };

/** Sama dengan private.membership_coverage_end di database */
function coverage(ms: M[], from: string): string | null {
  let end = "";
  for (const r of [...ms].filter((x) => x.end_date >= from).sort((a, b) => a.start_date.localeCompare(b.start_date))) {
    if (end === "") {
      if (r.start_date > from) return null;
      end = r.end_date;
    } else if (r.start_date <= addDays(end, 1)) {
      if (r.end_date > end) end = r.end_date;
    } else break;
  }
  return end || null;
}

export default function JualPaket() {
  const sb = createClient();
  const { m, a, trainers, loaded } = useCatalog();
  const today = todayJkt();
  const [q, setQ] = useState("");
  const [hits, setHits] = useState<P[]>([]);
  const [p, setP] = useState<P | null>(null);
  const [ms, setMs] = useState<M[]>([]);
  const [f, setF] = useState({ addon: "", coach: "", mulai: today, ext: "", bayar: "tunai", ref: "" });
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);

  useEffect(() => {
    if (q.trim().length < 2) { setHits([]); return; }
    const t = setTimeout(async () => {
      const s = q.trim().replace(/[%,]/g, "");
      const { data } = await sb.from("persons").select("id, full_name, phone, status").or(`full_name.ilike.%${s}%,phone.ilike.%${s}%`).neq("status", "prospek").limit(8);
      setHits((data as P[]) ?? []);
    }, 250);
    return () => clearTimeout(t);
  }, [q, sb]);

  async function pick(x: P) {
    setP(x); setHits([]); setQ(""); setMsg(null);
    const { data } = await sb.from("memberships").select("start_date, end_date").eq("person_id", x.id).eq("status", "aktif");
    setMs((data as M[]) ?? []);
  }

  const ad = a.find((x) => x.id === f.addon);
  const cover = coverage(ms, today);
  const adEnd = ad ? endAfterMonths(f.mulai, ad.duration_months ?? 0) : null;
  const startBad = f.mulai < today || f.mulai > addDays(today, 30);
  const needExt = !!(cover && adEnd && adEnd > cover);
  const ext = m.find((x) => x.id === f.ext);
  const extEnd = cover && ext ? endAfterMonths(addDays(cover, 1), ext.duration_months) : null;
  const ok = !!p && !!ad && !!cover && !startBad && (!needExt || (!!extEnd && extEnd >= adEnd!)) && (ad.category !== "pt" || !!f.coach) && (f.bayar === "tunai" || !!f.ref.trim());
  const total = (ad ? Number(ad.price) : 0) + (needExt && ext ? Number(ext.price) : 0);

  async function sell() {
    if (!ok || !p || !ad) return;
    setBusy(true); setMsg(null);
    const { data, error } = await sb.rpc("sell_addon", {
      p_person_id: p.id, p_addon_package_id: ad.id, p_trainer_id: ad.category === "pt" ? f.coach : null, p_start: f.mulai,
      p_method: f.bayar, p_reference: f.ref || null, p_extend_package_id: needExt ? ext!.id : null,
    });
    setBusy(false);
    if (error) return setMsg({ ok: false, text: errMsg(error) });
    setMsg({ ok: true, text: `${ad.name} untuk ${p.full_name}: struk ${data.receipt_no} · ${rp(data.total)}.` });
    pick(p); setF({ ...f, addon: "", ext: "", ref: "" });
  }

  if (!loaded) return <p className="text-muted">Memuat…</p>;
  return (
    <div className="grid gap-6 lg:grid-cols-[1fr_1fr] max-w-5xl">
      <section className="card flex flex-col gap-3">
        <h2 className="font-bold">1. Pilih member</h2>
        <input className="input" placeholder="Cari nama atau no. HP…" value={q} onChange={(e) => setQ(e.target.value)} />
        {hits.map((h) => <button key={h.id} onClick={() => pick(h)} className="text-left rounded-lg border border-line px-3 py-2 hover:border-brand"><b>{h.full_name}</b> · {h.phone} · {h.status}</button>)}
        {p && (
          <div className={`rounded-xl px-4 py-3 text-sm ${cover ? "bg-soft" : "bg-red-100 text-red-900"}`}>
            <b>{p.full_name}</b> · {p.phone}<br />
            {cover ? `Membership aktif s/d ${tgl(cover)}` : "Membership tidak aktif. PT dan kelas hanya untuk member aktif — perpanjang membership dulu."}
          </div>
        )}
      </section>
      <section className="card flex flex-col gap-3">
        <h2 className="font-bold">2. Paket</h2>
        <label className="field">Paket PT / kelas
          <select className="input" value={f.addon} onChange={(e) => setF({ ...f, addon: e.target.value, ext: "" })}>
            <option value="">Pilih…</option>{a.map((x) => <option key={x.id} value={x.id}>{addonLabel(x)} · {rp(x.price)}</option>)}
          </select>
        </label>
        {ad?.category === "pt" && (
          <label className="field">Personal trainer
            <select className="input" value={f.coach} onChange={(e) => setF({ ...f, coach: e.target.value })}><option value="">Pilih…</option>{trainers.map((t) => <option key={t.id} value={t.id}>{t.full_name}</option>)}</select>
          </label>
        )}
        <label className="field">Tanggal mulai (hari ini s/d 30 hari)<input className="input" type="date" min={today} max={addDays(today, 30)} value={f.mulai} onChange={(e) => setF({ ...f, mulai: e.target.value, ext: "" })} /></label>
        {ad && p && cover && (
          <div className={`rounded-xl px-4 py-3 text-sm ${needExt && !ext ? "bg-amber-100 text-amber-900" : "bg-emerald-100 text-emerald-900"}`}>
            {ad.name}: {tgl(f.mulai)} s/d {tgl(adEnd)}{needExt ? (ext ? ` · membership diperpanjang s/d ${tgl(extEnd)}` : `, melewati membership (berakhir ${tgl(cover)}). Pilih perpanjangan di bawah.`) : ". Sisa sesi hangus setelah tanggal akhir."}
          </div>
        )}
        {needExt && (
          <label className="field">Perpanjang membership di transaksi yang sama
            <select className="input" value={f.ext} onChange={(e) => setF({ ...f, ext: e.target.value })}>
              <option value="">Pilih…</option>
              {m.filter((x) => endAfterMonths(addDays(cover!, 1), x.duration_months) >= adEnd!).map((x) => <option key={x.id} value={x.id}>{x.name} · s/d {tgl(endAfterMonths(addDays(cover!, 1), x.duration_months))} · {rp(x.price)}</option>)}
            </select>
          </label>
        )}
        <label className="field">Cara bayar<select className="input" value={f.bayar} onChange={(e) => setF({ ...f, bayar: e.target.value })}>{METHODS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></label>
        {f.bayar !== "tunai" && <label className="field">Referensi pembayaran<input className="input" value={f.ref} onChange={(e) => setF({ ...f, ref: e.target.value })} /></label>}
        <div className="flex items-center justify-between border-t border-line pt-3"><span className="text-muted">Total</span><b className="text-xl">{rp(total)}</b></div>
        <button className="btn btn-primary" disabled={!ok || busy} onClick={sell}>{busy ? "Menyimpan…" : "Jual & catat pembayaran"}</button>
        {msg && <div role="status" className={`rounded-xl px-4 py-3 font-semibold ${msg.ok ? "bg-emerald-100 text-emerald-900" : "bg-red-100 text-red-900"}`}>{msg.text}</div>}
      </section>
    </div>
  );
}
