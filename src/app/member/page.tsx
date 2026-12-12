import MobileFrame from "@/components/MobileFrame";
import MemberLive from "./MemberLive";
import { createClient } from "@/lib/supabase/server";
import { requireMember } from "@/lib/who";
import { jam, tgl, todayJkt } from "@/lib/format";

export default async function MemberHome() {
  const who = await requireMember();
  const sb = await createClient();
  const today = todayJkt();
  const [{ data: ms }, { data: addons }, { data: visits }] = await Promise.all([
    sb.from("memberships").select("package_name_snapshot, start_date, end_date").eq("status", "aktif").gte("end_date", today).order("start_date"),
    sb.from("addon_subscriptions").select("id, package_name_snapshot, category, sessions_total, sessions_used, start_date, end_date, staff!addon_subscriptions_trainer_id_fkey(full_name)").eq("status", "aktif").order("end_date"),
    sb.from("checkins").select("id, checkin_at, checkout_at").order("checkin_at", { ascending: false }).limit(5),
  ]);
  const end = ms?.length ? ms[ms.length - 1].end_date : null;
  const inside = !!visits?.[0] && !visits[0].checkout_at;
  return (
    <MobileFrame title={`Halo, ${who.full_name.split(" ")[0]}`} sub={end ? `Membership aktif s/d ${tgl(end)}` : "Membership tidak aktif"}>
      <MemberLive inside={inside} active={!!end} addons={(addons ?? []).map((a) => ({ id: a.id, name: a.package_name_snapshot, pt: a.category === "pt", left: a.sessions_total - a.sessions_used, total: a.sessions_total, end: a.end_date, coach: (a.staff as unknown as { full_name: string } | null)?.full_name ?? null }))} />
      <section className="card">
        <h2 className="font-bold mb-2">Membership</h2>
        {ms?.length ? ms.map((m) => <div key={m.start_date} className="flex justify-between border-b border-line py-1.5 text-sm"><span>{m.package_name_snapshot}</span><span>{tgl(m.start_date)} – {tgl(m.end_date)}</span></div>) : <p className="text-sm text-muted">Tidak ada membership aktif. Perpanjang di kasir.</p>}
      </section>
      <section className="card">
        <h2 className="font-bold mb-2">Kunjungan terakhir</h2>
        {visits?.length ? visits.map((v) => <div key={v.id} className="flex justify-between border-b border-line py-1.5 text-sm"><span>{tgl(v.checkin_at)}</span><span>{jam(v.checkin_at)} – {v.checkout_at ? jam(v.checkout_at) : "di dalam"}</span></div>) : <p className="text-sm text-muted">Belum ada kunjungan.</p>}
      </section>
    </MobileFrame>
  );
}
