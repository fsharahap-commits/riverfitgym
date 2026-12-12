import { createClient } from "@/lib/supabase/server";
import { rp, todayJkt } from "@/lib/format";

export default async function OwnerHome() {
  const sb = await createClient();
  const today = todayJkt();
  const since = `${today}T00:00:00+07:00`;
  const monthStart = `${today.slice(0, 8)}01T00:00:00+07:00`;
  const [act, vis, inside, payToday, payMonth, pending, pt] = await Promise.all([
    sb.from("memberships").select("person_id", { count: "exact", head: true }).eq("status", "aktif").lte("start_date", today).gte("end_date", today),
    sb.from("checkins").select("id", { count: "exact", head: true }).gte("checkin_at", since),
    sb.from("checkins").select("id", { count: "exact", head: true }).is("checkout_at", null),
    sb.from("payments").select("amount").neq("status", "void").gte("received_at", since),
    sb.from("payments").select("amount").neq("status", "void").gte("received_at", monthStart),
    sb.from("payments").select("id", { count: "exact", head: true }).eq("status", "menunggu_verifikasi"),
    sb.from("addon_subscriptions").select("id", { count: "exact", head: true }).eq("status", "aktif").eq("category", "pt"),
  ]);
  const sum = (r: { data: { amount: number }[] | null }) => (r.data ?? []).reduce((a, x) => a + Number(x.amount), 0);
  const kpi: [string, string, string?][] = [
    ["Member aktif", String(act.count ?? 0)],
    ["Kunjungan hari ini", String(vis.count ?? 0), `${inside.count ?? 0} sedang di dalam`],
    ["Pendapatan hari ini", rp(sum(payToday))],
    ["Pendapatan bulan ini", rp(sum(payMonth))],
    ["Menunggu verifikasi", String(pending.count ?? 0), "QRIS/transfer/EDC belum dicocokkan mutasi"],
    ["Paket PT aktif", String(pt.count ?? 0)],
  ];
  return (
    <div className="flex flex-col gap-6">
      <div className="grid grid-cols-2 lg:grid-cols-3 gap-4">
        {kpi.map(([l, v, s]) => (
          <div key={l} className="card"><div className="text-sm text-muted">{l}</div><div className="mt-1 text-3xl font-bold">{v}</div>{s && <div className="text-xs text-muted mt-1">{s}</div>}</div>
        ))}
      </div>
      <p className="text-sm text-muted">Angka dihitung langsung dari database. Laporan lengkap, multi-cabang, dan ekspor accounting menyusul di fase 2.</p>
    </div>
  );
}
