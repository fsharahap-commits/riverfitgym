"use client";
import Link from "next/link";
import { useMemo, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { addonLabel, METHODS, useCatalog } from "@/lib/catalog";
import { addDays, endAfterMonths, errMsg, rp, tgl, todayJkt } from "@/lib/format";

export default function MemberBaru() {
  const sb = createClient();
  const { m, a, trainers, loaded } = useCatalog();
  const today = todayJkt();
  const empty = { nama: "", hp: "", email: "", alamat: "", paket: "", addon: "", coach: "", mulai: today, bayar: "tunai", ref: "", promo: false, setujuFoto: false };
  const [f, setF] = useState(empty);
  const [file, setFile] = useState<File | null>(null);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const set = (k: keyof typeof empty, v: string | boolean) => setF((x) => ({ ...x, [k]: v }));

  const pk = m.find((x) => x.id === f.paket) ?? m[0];
  const ad = a.find((x) => x.id === f.addon);
  const memEnd = pk ? endAfterMonths(today, pk.duration_months) : today;
  const adEnd = ad ? endAfterMonths(f.mulai, ad.duration_months ?? 0) : null;
  const startBad = !!ad && (f.mulai < today || f.mulai > addDays(today, 30));
  const over = !!ad && !!adEnd && adEnd > memEnd;
  const fix = over ? m.find((x) => endAfterMonths(today, x.duration_months) >= adEnd!) : null;
  const total = (pk ? Number(pk.price) + Number(pk.registration_fee) : 0) + (ad ? Number(ad.price) : 0);

  const missing = useMemo(() => {
    const r: string[] = [];
    if (!f.nama.trim()) r.push("nama"); if (!f.hp.trim()) r.push("no. HP"); if (!f.email.trim()) r.push("email"); if (!f.alamat.trim()) r.push("alamat");
    if (!file) r.push("foto wajah"); if (!f.setujuFoto) r.push("persetujuan foto");
    if (ad?.category === "pt" && !f.coach) r.push("personal trainer");
    if (startBad) r.push("tanggal mulai paket tambahan"); if (over) r.push("membership lebih pendek dari paket tambahan");
    if (f.bayar !== "tunai" && !f.ref.trim()) r.push("referensi pembayaran");
    return r;
  }, [f, file, ad, startBad, over]);

  async function save() {
    if (!pk || missing.length) return;
    setBusy(true); setMsg(null);
    try {
      const { data: who } = await sb.rpc("app_whoami");
      const path = `${who.gym_id}/${crypto.randomUUID()}.${(file!.name.split(".").pop() || "jpg").toLowerCase()}`;
      const up = await sb.storage.from("member-photos").upload(path, file!, { contentType: file!.type || "image/jpeg" });
      if (up.error) throw up.error;
      const { data, error } = await sb.rpc("register_member", {
        p_full_name: f.nama, p_phone: f.hp, p_email: f.email, p_address: f.alamat, p_photo_path: path,
        p_package_id: pk.id, p_method: f.bayar, p_reference: f.ref || null,
        p_addon_package_id: ad?.id ?? null, p_trainer_id: ad?.category === "pt" ? f.coach : null, p_addon_start: ad ? f.mulai : null,
        p_consent_marketing: f.promo,
      });
      if (error) throw error;
      setMsg({ ok: true, text: `${f.nama} terdaftar · struk ${data.receipt_no} · ${rp(data.total)}. Member bisa login di aplikasi dengan email ${f.email}.` });
      setF({ ...empty, paket: f.paket }); setFile(null);
    } catch (e) { setMsg({ ok: false, text: errMsg(e) }); }
    finally { setBusy(false); }
  }

  if (!loaded) return <p className="text-muted">Memuat paket…</p>;
  if (!m.length) return <div className="card">Belum ada paket membership. Owner perlu menambahkannya di <Link className="text-brand font-semibold" href="/owner/paket">Paket &amp; harga</Link>.</div>;

  return (
    <section className="card flex flex-col gap-5 max-w-5xl">
      <div className="grid gap-4 md:grid-cols-2">
        {([["nama", "Nama lengkap *"], ["hp", "No. HP (WhatsApp) *"], ["email", "Email * (dipakai login aplikasi member)"], ["alamat", "Alamat *"]] as const).map(([k, l]) => (
          <label key={k} className="field">{l}<input className="input" type={k === "email" ? "email" : "text"} inputMode={k === "hp" ? "tel" : undefined} value={f[k]} onChange={(e) => set(k, e.target.value)} /></label>
        ))}
        <label className="field">Membership basic (akses gym)
          <select className="input" value={pk?.id} onChange={(e) => set("paket", e.target.value)}>
            {m.map((x) => <option key={x.id} value={x.id}>{x.name} · {rp(x.price)}{Number(x.registration_fee) ? ` + registrasi ${rp(x.registration_fee)}` : ""}</option>)}
          </select>
        </label>
        <label className="field">Tambahan (opsional)
          <select className="input" value={f.addon} onChange={(e) => set("addon", e.target.value)}>
            <option value="">Tidak ada</option>
            {a.map((x) => <option key={x.id} value={x.id}>{addonLabel(x)} · {rp(x.price)}</option>)}
          </select>
        </label>
        {ad?.category === "pt" && (
          <label className="field">Personal trainer (pilihan member)
            <select className="input" value={f.coach} onChange={(e) => set("coach", e.target.value)}>
              <option value="">Pilih…</option>{trainers.map((t) => <option key={t.id} value={t.id}>{t.full_name}</option>)}
            </select>
          </label>
        )}
        {ad && <label className="field">Mulai paket tambahan<input className="input" type="date" min={today} max={addDays(today, 30)} value={f.mulai} onChange={(e) => set("mulai", e.target.value)} /></label>}
        <label className="field">Cara bayar
          <select className="input" value={f.bayar} onChange={(e) => set("bayar", e.target.value)}>{METHODS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>
        </label>
        {f.bayar !== "tunai" && <label className="field">Referensi (no. ref / 4 digit akhir / nama pengirim)<input className="input" value={f.ref} onChange={(e) => set("ref", e.target.value)} /></label>}
      </div>

      {ad && (
        <div className={`flex flex-wrap items-center justify-between gap-3 rounded-xl px-4 py-3 text-sm ${startBad || over ? "bg-amber-100 text-amber-900" : "bg-emerald-100 text-emerald-900"}`}>
          <span>{startBad ? "Tanggal mulai harus antara hari ini dan 30 hari ke depan." : `${ad.name}: ${tgl(f.mulai)} s/d ${tgl(adEnd)} · membership s/d ${tgl(memEnd)}.${over ? " Paket tambahan tidak boleh lebih panjang dari membership." : " Sisa sesi hangus setelah tanggal akhir."}`}</span>
          {fix && <button className="btn btn-dark" onClick={() => set("paket", fix.id)}>Ganti ke {fix.name}</button>}
        </div>
      )}

      <div className="grid gap-4 md:grid-cols-2">
        <label className="flex flex-col gap-2 rounded-2xl border-2 border-dashed border-[#9aa6c6] p-4 text-sm font-semibold">
          Foto wajah * (dipakai verifikasi saat check-in)
          <input type="file" accept="image/*" capture="user" onChange={(e) => setFile(e.target.files?.[0] ?? null)} />
          {file && <span className="font-normal text-muted">{file.name}</span>}
        </label>
        <div className="flex flex-col gap-2 text-sm">
          <label className="flex gap-2"><input type="checkbox" checked={f.setujuFoto} onChange={(e) => set("setujuFoto", e.target.checked)} /> Member setuju foto wajah dipakai untuk verifikasi masuk (wajib)</label>
          <label className="flex gap-2"><input type="checkbox" checked={f.promo} onChange={(e) => set("promo", e.target.checked)} /> Member setuju menerima promo lewat email/WA</label>
          <p className="text-muted">Tanda tangan waiver digital menyusul di fase 2; sementara pakai formulir kertas.</p>
        </div>
      </div>

      <div className="flex flex-wrap items-center gap-4 border-t border-line pt-4">
        <div><div className="text-sm text-muted">Total</div><div className="text-2xl font-bold">{rp(total)}</div></div>
        <button className="btn btn-primary ml-auto" onClick={save} disabled={busy || missing.length > 0}>{busy ? "Menyimpan…" : "Simpan & aktifkan"}</button>
      </div>
      {missing.length > 0 && (f.nama || f.hp) && <div className="rounded-xl bg-orange-50 px-3 py-2 text-sm text-orange-900">Belum lengkap: {missing.join(", ")}</div>}
      {msg && <div role="status" className={`rounded-xl px-4 py-3 font-semibold ${msg.ok ? "bg-emerald-100 text-emerald-900" : "bg-red-100 text-red-900"}`}>{msg.text}</div>}
    </section>
  );
}
