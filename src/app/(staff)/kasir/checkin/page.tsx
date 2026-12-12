"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { errMsg, jam, tgl } from "@/lib/format";

type Preview = { person_id: string; full_name: string; phone: string; photo_path: string; status: string; membership_end: string | null; inside: boolean; addons: { name: string; left: number; end: string }[] };
type Inside = { id: string; checkin_at: string; person_id: string; persons: { full_name: string } | null };

declare global {
  interface Window { BarcodeDetector?: new (o: { formats: string[] }) => { detect: (s: CanvasImageSource) => Promise<{ rawValue: string }[]> } }
}

export default function Checkin() {
  const sb = createClient();
  const [token, setToken] = useState("");
  const [pv, setPv] = useState<Preview | null>(null);
  const [photo, setPhoto] = useState<string | null>(null);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const [inside, setInside] = useState<Inside[]>([]);
  const [cam, setCam] = useState(false);
  const video = useRef<HTMLVideoElement>(null);
  const inputRef = useRef<HTMLInputElement>(null);

  const loadInside = useCallback(async () => {
    const { data } = await sb.from("checkins").select("id, checkin_at, person_id, persons(full_name)").is("checkout_at", null).order("checkin_at", { ascending: false });
    setInside((data as unknown as Inside[]) ?? []);
  }, [sb]);
  useEffect(() => { loadInside(); }, [loadInside]);

  const preview = useCallback(async (t: string) => {
    setMsg(null); setPv(null); setPhoto(null);
    const { data, error } = await sb.rpc("checkin_preview", { p_token: t.trim() });
    if (error) return setMsg({ ok: false, text: errMsg(error) });
    setPv(data as Preview);
    const { data: url } = await sb.storage.from("member-photos").createSignedUrl((data as Preview).photo_path, 120);
    setPhoto(url?.signedUrl ?? null);
  }, [sb]);

  // Kamera: pakai BarcodeDetector bawaan browser (Chrome/Edge/Android). Scanner USB bekerja lewat kolom teks.
  useEffect(() => {
    if (!cam) return;
    let stop = false; let stream: MediaStream | null = null;
    (async () => {
      if (!window.BarcodeDetector) { setMsg({ ok: false, text: "Browser ini belum mendukung scan kamera. Pakai scanner USB atau Chrome." }); setCam(false); return; }
      const det = new window.BarcodeDetector({ formats: ["qr_code"] });
      stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: "environment" } });
      if (video.current) { video.current.srcObject = stream; await video.current.play(); }
      while (!stop && video.current) {
        const codes = await det.detect(video.current).catch(() => []);
        if (codes[0]?.rawValue) { setToken(codes[0].rawValue); setCam(false); preview(codes[0].rawValue); break; }
        await new Promise((r) => setTimeout(r, 300));
      }
    })().catch((e) => { setMsg({ ok: false, text: errMsg(e) }); setCam(false); });
    return () => { stop = true; stream?.getTracks().forEach((t) => t.stop()); };
  }, [cam, preview]);

  async function confirm() {
    const { error } = await sb.rpc("checkin_confirm", { p_token: token.trim() });
    if (error) return setMsg({ ok: false, text: errMsg(error) });
    setMsg({ ok: true, text: `${pv?.full_name} berhasil check-in.` });
    setPv(null); setToken(""); loadInside(); inputRef.current?.focus();
  }
  async function assist(personId: string, name: string) {
    const { error } = await sb.rpc("checkout_assist", { p_person_id: personId });
    if (error) return setMsg({ ok: false, text: errMsg(error) });
    setMsg({ ok: true, text: `${name} dibantu check-out (tercatat atas nama Anda).` }); loadInside();
  }

  return (
    <div className="grid gap-6 lg:grid-cols-[1.1fr_1fr]">
      <section className="card flex flex-col gap-4">
        <h2 className="font-bold">Scan QR member</h2>
        <form onSubmit={(e) => { e.preventDefault(); if (token) preview(token); }} className="flex gap-2">
          <input ref={inputRef} autoFocus className="input flex-1" placeholder="Scan dengan scanner / kamera, atau tempel kode" value={token} onChange={(e) => setToken(e.target.value)} />
          <button className="btn btn-primary">Cek</button>
        </form>
        <button className="btn btn-ghost self-start" onClick={() => setCam(!cam)}>{cam ? "Tutup kamera" : "Scan dengan kamera"}</button>
        {cam && <video ref={video} className="w-full max-w-sm rounded-xl bg-black" muted playsInline />}
        {msg && <div role="status" className={`rounded-xl px-4 py-3 font-semibold ${msg.ok ? "bg-emerald-100 text-emerald-900" : "bg-red-100 text-red-900"}`}>{msg.text}</div>}
        {pv && (
          <div className="flex flex-wrap gap-4 rounded-2xl border border-line p-4">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            {photo ? <img src={photo} alt={`Foto registrasi ${pv.full_name}`} className="h-40 w-32 rounded-xl object-cover" /> : <div className="h-40 w-32 rounded-xl bg-soft" />}
            <div className="flex flex-1 flex-col gap-1.5 min-w-[200px]">
              <div className="text-xl font-bold">{pv.full_name}</div>
              <div className="text-sm text-muted">{pv.phone} · status {pv.status}</div>
              <div className="text-sm">Membership: {pv.membership_end ? <b>aktif s/d {tgl(pv.membership_end)}</b> : <b className="text-red-700">tidak aktif</b>}</div>
              {pv.addons.map((a) => <div key={a.name} className="text-sm">{a.name}: sisa {a.left} · s/d {tgl(a.end)}</div>)}
              <p className="text-sm font-semibold text-amber-800">Cocokkan wajah dengan foto sebelum konfirmasi.</p>
              <div className="flex gap-2 mt-1">
                <button className="btn btn-primary" onClick={confirm} disabled={pv.inside || !pv.membership_end}>{pv.inside ? "Sudah di dalam" : "Wajah cocok, check-in"}</button>
                <button className="btn btn-ghost" onClick={() => { setPv(null); setToken(""); }}>Batal</button>
              </div>
            </div>
          </div>
        )}
      </section>
      <section className="card">
        <h2 className="font-bold mb-2">Di dalam sekarang ({inside.length})</h2>
        <p className="text-sm text-muted mb-2">Member check-out sendiri dari aplikasi. Kasir hanya membantu bila lupa.</p>
        <table className="t">
          <thead><tr><th scope="col">Member</th><th scope="col">Masuk</th><th scope="col"><span className="sr-only">Aksi</span></th></tr></thead>
          <tbody>{inside.map((c) => (
            <tr key={c.id}><td>{c.persons?.full_name}</td><td>{jam(c.checkin_at)}</td>
              <td><button className="text-sm font-semibold text-brand" onClick={() => assist(c.person_id, c.persons?.full_name ?? "")}>Bantu check-out</button></td></tr>
          ))}</tbody>
        </table>
      </section>
    </div>
  );
}
