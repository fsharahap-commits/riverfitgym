import MobileFrame from "@/components/MobileFrame";
import { createClient } from "@/lib/supabase/server";
import { requireStaff } from "@/lib/who";
import { tgl } from "@/lib/format";

export default async function CoachHome() {
  const who = await requireStaff(["trainer", "owner"]);
  const sb = await createClient();
  const { data } = await sb.from("addon_subscriptions").select("id, package_name_snapshot, sessions_total, sessions_used, end_date, status, persons(full_name, phone)")
    .eq("trainer_id", who.staff_id).in("status", ["aktif", "selesai"]).order("end_date");
  const rows = data ?? [];
  const used = rows.reduce((a, r) => a + r.sessions_used, 0);
  return (
    <MobileFrame title="Coach" sub={who.full_name}>
      <section className="card grid grid-cols-2 gap-3 text-center">
        <div><div className="text-3xl font-bold">{rows.filter((r) => r.status === "aktif").length}</div><div className="text-sm text-muted">Klien aktif</div></div>
        <div><div className="text-3xl font-bold">{used}</div><div className="text-sm text-muted">Sesi terkonfirmasi</div></div>
      </section>
      <section className="card flex flex-col gap-2">
        <h2 className="font-bold">Klien PT</h2>
        {rows.map((r) => {
          const p = r.persons as unknown as { full_name: string; phone: string } | null;
          return (
            <div key={r.id} className="rounded-xl border border-line p-3 text-sm">
              <div className="flex justify-between"><b>{p?.full_name}</b><span>{r.sessions_total - r.sessions_used}/{r.sessions_total} sesi</span></div>
              <div className="text-muted">{r.package_name_snapshot} · s/d {tgl(r.end_date)}</div>
              {p?.phone && <a className="text-brand font-semibold" href={`https://wa.me/${p.phone.replace(/^0/, "62").replace(/\D/g, "")}`}>Chat WhatsApp</a>}
            </div>
          );
        })}
        {!rows.length && <p className="text-sm text-muted">Belum ada klien.</p>}
      </section>
      <p className="text-xs text-muted text-center">Sesi berkurang setelah member menekan konfirmasi di aplikasinya. Jadwal mengajar kelas dan rincian insentif menyusul di fase 2.</p>
    </MobileFrame>
  );
}
