"use client";
import { useCallback, useEffect, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { errMsg, jam, rp } from "@/lib/format";

type Shift = { id: string; opened_at: string; opening_float: number };

export default function ShiftPage() {
  const sb = createClient();
  const [shift, setShift] = useState<Shift | null | undefined>(undefined);
  const [byMethod, setByMethod] = useState<Record<string, number>>({});
  const [float, setFloat] = useState("200000");
  const [counted, setCounted] = useState("");
  const [note, setNote] = useState("");
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);

  const load = useCallback(async () => {
    const { data: who } = await sb.rpc("app_whoami");
    const { data } = await sb.from("shifts").select("id, opened_at, opening_float").eq("cashier_id", who?.staff_id).is("closed_at", null).maybeSingle();
    setShift(data);
    if (data) {
      const { data: pays } = await sb.from("payments").select("method, amount").eq("shift_id", data.id).neq("status", "void");
      const m: Record<string, number> = {};
      (pays ?? []).forEach((p) => (m[p.method] = (m[p.method] ?? 0) + Number(p.amount)));
      setByMethod(m);
    }
  }, [sb]);
  useEffect(() => { load(); }, [load]);

  async function open() {
    const { error } = await sb.rpc("shift_open", { p_opening_float: Number(float.replace(/\D/g, "")) || 0 });
    if (error) return setMsg({ ok: false, text: errMsg(error) });
    setMsg({ ok: true, text: "Shift dibuka." });
    load();
  }
  async function close() {
    if (!counted) return setMsg({ ok: false, text: "Hitung uang tunai di laci dan isi jumlahnya." });
    const { data, error } = await sb.rpc("shift_close", { p_counted_cash: Number(counted.replace(/\D/g, "")), p_note: note });
    if (error) return setMsg({ ok: false, text: errMsg(error) });
    const v = Number(data.variance);
    setMsg({ ok: v === 0, text: `Shift ditutup. Seharusnya ${rp(data.expected)}, dihitung ${rp(data.counted)}, selisih ${rp(v)}.` });
    setCounted(""); setNote(""); load();
  }

  if (shift === undefined) return <p className="text-muted">Memuat…</p>;
  return (
    <div className="grid gap-6 md:grid-cols-2 max-w-4xl">
      {!shift ? (
        <section className="card flex flex-col gap-3">
          <h2 className="font-bold">Buka shift</h2>
          <label className="field">Modal awal di laci (Rp)<input className="input" inputMode="numeric" value={float} onChange={(e) => setFloat(e.target.value)} /></label>
          <button className="btn btn-primary" onClick={open}>Buka shift</button>
        </section>
      ) : (
        <>
          <section className="card flex flex-col gap-2">
            <h2 className="font-bold">Shift berjalan</h2>
            <p className="text-sm text-muted">Dibuka {jam(shift.opened_at)} · modal {rp(shift.opening_float)}</p>
            {["tunai", "qris_statis", "transfer", "edc"].map((m) => (
              <div key={m} className="flex justify-between border-b border-line py-1.5 text-sm"><span>{{ tunai: "Tunai", qris_statis: "QRIS statis", transfer: "Transfer", edc: "EDC" }[m]}</span><b>{rp(byMethod[m] ?? 0)}</b></div>
            ))}
          </section>
          <section className="card flex flex-col gap-3">
            <h2 className="font-bold">Tutup shift (blind closing)</h2>
            <p className="text-sm text-muted">Hitung uang tunai fisik tanpa melihat angka sistem. Selisih tercatat otomatis.</p>
            <label className="field">Uang tunai dihitung (Rp)<input className="input" inputMode="numeric" value={counted} onChange={(e) => setCounted(e.target.value)} /></label>
            <label className="field">Catatan<input className="input" value={note} onChange={(e) => setNote(e.target.value)} /></label>
            <button className="btn btn-dark" onClick={close}>Tutup shift</button>
          </section>
        </>
      )}
      {msg && <div role="status" className={`md:col-span-2 rounded-xl px-4 py-3 font-semibold ${msg.ok ? "bg-emerald-100 text-emerald-900" : "bg-red-100 text-red-900"}`}>{msg.text}</div>}
    </div>
  );
}
