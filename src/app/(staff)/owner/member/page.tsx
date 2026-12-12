import { createClient } from "@/lib/supabase/server";
import { tgl } from "@/lib/format";

type Row = { id: string; full_name: string; phone: string; email: string | null; status: string; user_id: string | null; memberships: { end_date: string; status: string; package_name_snapshot: string }[] };

export default async function Members() {
  const sb = await createClient();
  const { data } = await sb.from("persons").select("id, full_name, phone, email, status, user_id, memberships(end_date, status, package_name_snapshot)").neq("status", "prospek").order("full_name").limit(500);
  const rows = (data as unknown as Row[]) ?? [];
  return (
    <section className="card overflow-x-auto">
      <p className="text-sm text-muted mb-3">Data member hanya bisa diubah owner. Tidak ada hapus; nonaktifkan dan ajukan perubahan menyusul di fase 2.</p>
      <table className="t">
        <thead><tr><th scope="col">Nama</th><th scope="col">No. HP</th><th scope="col">Email</th><th scope="col">Status</th><th scope="col">Membership terakhir</th><th scope="col">Aplikasi</th></tr></thead>
        <tbody>{rows.map((r) => {
          const last = [...r.memberships].filter((m) => m.status === "aktif").sort((a, b) => b.end_date.localeCompare(a.end_date))[0];
          return (
            <tr key={r.id}><th scope="row">{r.full_name}</th><td>{r.phone}</td><td>{r.email}</td><td>{r.status}</td>
              <td>{last ? `${last.package_name_snapshot} · s/d ${tgl(last.end_date)}` : "—"}</td><td>{r.user_id ? "Sudah login" : "Belum"}</td></tr>
          );
        })}
          {!rows.length && <tr><td colSpan={6} className="text-muted">Belum ada member.</td></tr>}
        </tbody>
      </table>
    </section>
  );
}
