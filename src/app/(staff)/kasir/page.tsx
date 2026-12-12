import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { requireStaff } from "@/lib/who";
import { jam, rp, todayJkt } from "@/lib/format";

export default async function KasirHome() {
  const who = await requireStaff(["owner", "manager", "supervisor", "cashier"]);
  const sb = await createClient();
  const since = `${todayJkt()}T00:00:00+07:00`;
  const [{ data: shift }, { count: visits }, { data: inside }] = await Promise.all([
    sb.from("shifts").select("id, opened_at, opening_float").eq("cashier_id", who.staff_id).is("closed_at", null).maybeSingle(),
    sb.from("checkins").select("id", { count: "exact", head: true }).gte("checkin_at", since),
    sb.from("checkins").select("id, checkin_at, persons(full_name)").is("checkout_at", null).order("checkin_at", { ascending: false }).limit(8),
  ]);
  let sales = 0;
  if (shift) {
    const { data } = await sb.from("payments").select("amount").eq("shift_id", shift.id).neq("status", "void");
    sales = (data ?? []).reduce((a, p) => a + Number(p.amount), 0);
  }
  const kpi = [
    ["Shift", shift ? `Buka sejak ${jam(shift.opened_at)}` : "Belum dibuka"],
    ["Penjualan shift ini", rp(sales)],
    ["Kunjungan hari ini", String(visits ?? 0)],
    ["Sedang di dalam", String(inside?.length ?? 0)],
  ];
  return (
    <div className="flex flex-col gap-6">
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
        {kpi.map(([l, v]) => (
          <div key={l} className="card"><div className="text-sm text-muted">{l}</div><div className="mt-1 text-2xl font-bold">{v}</div></div>
        ))}
      </div>
      {!shift && (
        <div className="card flex flex-wrap items-center justify-between gap-3 border-amber-300 bg-amber-50">
          <span className="font-semibold text-amber-900">Buka shift dulu sebelum menerima pembayaran atau mendaftarkan member.</span>
          <Link href="/kasir/shift" className="btn btn-primary">Buka shift</Link>
        </div>
      )}
      <div className="grid gap-4 md:grid-cols-3">
        <Link href="/kasir/checkin" className="card hover:border-brand"><b>Check-in member</b><p className="text-sm text-muted mt-1">Scan QR dinamis dari aplikasi member, cocokkan wajah.</p></Link>
        <Link href="/kasir/member-baru" className="card hover:border-brand"><b>Daftar member baru</b><p className="text-sm text-muted mt-1">Data wajib, foto, membership, PT/kelas opsional.</p></Link>
        <Link href="/kasir/jual-paket" className="card hover:border-brand"><b>Jual PT & kelas</b><p className="text-sm text-muted mt-1">Untuk member aktif, dicek terhadap masa membership.</p></Link>
      </div>
      <section className="card">
        <h2 className="font-bold mb-2">Sedang di dalam</h2>
        {inside?.length ? (
          <table className="t"><thead><tr><th scope="col">Member</th><th scope="col">Masuk</th></tr></thead>
            <tbody>{inside.map((c) => (<tr key={c.id}><td>{(c.persons as unknown as { full_name: string } | null)?.full_name}</td><td>{jam(c.checkin_at)}</td></tr>))}</tbody></table>
        ) : <p className="text-sm text-muted">Belum ada member di dalam.</p>}
      </section>
    </div>
  );
}
