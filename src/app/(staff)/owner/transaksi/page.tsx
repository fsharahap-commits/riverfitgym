import { createClient } from "@/lib/supabase/server";
import { jam, rp, tgl } from "@/lib/format";

type Row = { id: string; receipt_no: string; total: number; status: string; created_at: string; persons: { full_name: string } | null; staff: { full_name: string } | null; payments: { method: string; status: string; reference: string | null }[] };
const ST: Record<string, string> = { menunggu_verifikasi: "bg-amber-100 text-amber-900", terverifikasi: "bg-emerald-100 text-emerald-900", void: "bg-red-100 text-red-900" };

export default async function Transaksi() {
  const sb = await createClient();
  const { data } = await sb.from("sales")
    .select("id, receipt_no, total, status, created_at, persons(full_name), staff!sales_created_by_fkey(full_name), payments(method, status, reference)")
    .order("created_at", { ascending: false }).limit(100);
  const rows = (data as unknown as Row[]) ?? [];
  return (
    <section className="card overflow-x-auto">
      <p className="text-sm text-muted mb-3">100 transaksi terakhir. Nominal dan metode terkunci; koreksi hanya lewat void oleh orang kedua. Pencocokan mutasi bank menyusul di fase 2.</p>
      <table className="t">
        <thead><tr><th scope="col">Struk</th><th scope="col">Waktu</th><th scope="col">Member</th><th scope="col">Kasir</th><th scope="col">Metode</th><th scope="col">Total</th><th scope="col">Status</th></tr></thead>
        <tbody>{rows.map((r) => {
          const p = r.payments[0];
          return (
            <tr key={r.id}><th scope="row">{r.receipt_no}</th><td>{tgl(r.created_at)} {jam(r.created_at)}</td><td>{r.persons?.full_name ?? "—"}</td><td>{r.staff?.full_name}</td>
              <td>{p ? { tunai: "Tunai", qris_statis: "QRIS", transfer: "Transfer", edc: "EDC" }[p.method] : "—"}{p?.reference ? <div className="text-xs text-muted">{p.reference}</div> : null}</td>
              <td>{rp(r.total)}</td><td>{p && <span className={`pill ${ST[r.status === "void" ? "void" : p.status]}`}>{r.status === "void" ? "void" : p.status.replace("_", " ")}</span>}</td></tr>
          );
        })}
          {!rows.length && <tr><td colSpan={7} className="text-muted">Belum ada transaksi.</td></tr>}
        </tbody>
      </table>
    </section>
  );
}
