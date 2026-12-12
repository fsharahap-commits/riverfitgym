import { createClient } from "@/lib/supabase/server";
import { tgl } from "@/lib/format";

type Row = { id: string; package_name_snapshot: string; category: string; sessions_total: number; sessions_used: number; start_date: string; end_date: string; status: string; persons: { full_name: string; phone: string } | null; staff: { full_name: string } | null };

export default async function ManagerHome() {
  const sb = await createClient();
  const { data } = await sb.from("addon_subscriptions")
    .select("id, package_name_snapshot, category, sessions_total, sessions_used, start_date, end_date, status, persons(full_name, phone), staff!addon_subscriptions_trainer_id_fkey(full_name)")
    .in("status", ["aktif"]).order("end_date");
  const rows = (data as unknown as Row[]) ?? [];
  return (
    <section className="card overflow-x-auto">
      <p className="text-sm text-muted mb-3">Paket PT dan kelas yang masih aktif, diurutkan dari yang paling dekat habis. Cuti membership otomatis memperpanjang masa paket.</p>
      <table className="t">
        <thead><tr><th scope="col">Member</th><th scope="col">Paket</th><th scope="col">Coach</th><th scope="col">Sisa</th><th scope="col">Masa</th></tr></thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.id}>
              <th scope="row">{r.persons?.full_name}<div className="text-xs font-normal text-muted">{r.persons?.phone}</div></th>
              <td>{r.package_name_snapshot}</td>
              <td>{r.staff?.full_name ?? "—"}</td>
              <td><b>{r.sessions_total ? r.sessions_total - r.sessions_used : "∞"}</b>{r.sessions_total ? ` / ${r.sessions_total}` : ""}</td>
              <td>{tgl(r.start_date)} – {tgl(r.end_date)}</td>
            </tr>
          ))}
          {!rows.length && <tr><td colSpan={5} className="text-muted">Belum ada paket aktif.</td></tr>}
        </tbody>
      </table>
    </section>
  );
}
