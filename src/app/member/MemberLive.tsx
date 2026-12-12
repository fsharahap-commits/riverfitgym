"use client";
import QRCode from "qrcode";
import { useCallback, useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";
import { errMsg, tgl } from "@/lib/format";

type A = { id: string; name: string; pt: boolean; left: number; total: number; end: string; coach: string | null };

export default function MemberLive({ inside, active, addons }: { inside: boolean; active: boolean; addons: A[] }) {
  const sb = createClient();
  const router = useRouter();
  const [img, setImg] = useState<string | null>(null);
  const [left, setLeft] = useState(30);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const [ask, setAsk] = useState<string | null>(null);

  const refresh = useCallback(async () => {
    const { data, error } = await sb.rpc("member_qr_token");
    if (error) return setMsg({ ok: false, text: errMsg(error) });
    setImg(await QRCode.toDataURL(data.token, { width: 520, margin: 1, color: { dark: "#0e1b45", light: "#ffffff" } }));
    setLeft(data.expires_in);
  }, [sb]);

  useEffect(() => { if (active && !inside) refresh(); }, [active, inside, refresh]);
  useEffect(() => {
    if (!active || inside) return;
    const t = setInterval(() => setLeft((s) => { if (s <= 1) { refresh(); return 30; } return s - 1; }), 1000);
    return () => clearInterval(t);
  }, [active, inside, refresh]);

  async function checkout() {
    const { error } = await sb.rpc("checkout_self");
    if (error) return setMsg({ ok: false, text: errMsg(error) });
    setMsg({ ok: true, text: "Check-out tercatat. Sampai jumpa!" }); router.refresh();
  }
  async function confirmPt(id: string) {
    const { data, error } = await sb.rpc("member_confirm_pt_session", { p_subscription_id: id });
    setAsk(null);
    if (error) return setMsg({ ok: false, text: errMsg(error) });
    setMsg({ ok: true, text: `Sesi PT dikonfirmasi. Sisa ${data} sesi.` }); router.refresh();
  }

  return (
    <>
      <section className="card flex flex-col items-center gap-3 text-center">
        {inside ? (
          <>
            <h2 className="text-lg font-bold">Anda sedang di dalam gym</h2>
            <button className="btn btn-primary w-full" onClick={checkout}>Check-out sekarang</button>
          </>
        ) : active ? (
          <>
            <h2 className="font-bold">QR masuk</h2>
            {/* eslint-disable-next-line @next/next/no-img-element */}
            {img ? <img src={img} alt="QR check-in, berganti setiap 30 detik" className="w-64 h-64" /> : <div className="h-64 w-64 rounded-xl bg-soft" />}
            <p className="text-sm text-muted">Tunjukkan ke kasir. Berganti dalam {left} detik, tangkapan layar tidak berlaku.</p>
          </>
        ) : (
          <p className="text-sm">Membership tidak aktif. Silakan perpanjang di kasir.</p>
        )}
        {msg && <div role="status" className={`w-full rounded-xl px-3 py-2 text-sm font-semibold ${msg.ok ? "bg-emerald-100 text-emerald-900" : "bg-red-100 text-red-900"}`}>{msg.text}</div>}
      </section>
      {addons.length > 0 && (
        <section className="card flex flex-col gap-3">
          <h2 className="font-bold">PT & kelas</h2>
          {addons.map((a) => (
            <div key={a.id} className="rounded-xl border border-line p-3 text-sm">
              <div className="flex justify-between"><b>{a.name}</b><span>{a.total ? `${a.left}/${a.total} sesi` : "unlimited"}</span></div>
              <div className="text-muted">{a.coach ? `${a.coach} · ` : ""}s/d {tgl(a.end)} · sisa sesi hangus setelah tanggal ini</div>
              {a.pt && a.left > 0 && (ask === a.id ? (
                <div className="mt-2 flex gap-2"><button className="btn btn-primary flex-1" onClick={() => confirmPt(a.id)}>Ya, sesi hari ini selesai</button><button className="btn btn-ghost" onClick={() => setAsk(null)}>Batal</button></div>
              ) : <button className="btn btn-ghost mt-2 w-full" onClick={() => setAsk(a.id)}>Konfirmasi sesi PT selesai</button>)}
            </div>
          ))}
        </section>
      )}
    </>
  );
}
