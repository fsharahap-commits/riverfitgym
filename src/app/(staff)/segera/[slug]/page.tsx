import Link from "next/link";
import { getWho, homeFor } from "@/lib/who";

const INFO: Record<string, [string, string]> = {
  pos: ["Kasir POS", "Produk, stok, keranjang, diskon dengan PIN supervisor, opname harian."],
  trial: ["Trial", "Daftar trial harian dengan jam pilihan, satu kali per nomor HP."],
  wa: ["WA klik hari ini", "Daftar pesan WhatsApp yang harus dikirim kasir sebelum tutup shift."],
  lapor: ["Lapor kerusakan alat", "Kasir melapor, owner menerima Telegram dan menghubungi vendor rekanan."],
  ubah: ["Ajukan perubahan data", "Perubahan master data menunggu persetujuan owner."],
  kelas: ["Jadwal kelas", "Zumba, yoga, pilates: jadwal mingguan, instruktur, booking & waitlist."],
  komisi: ["Komisi & insentif", "Komisi penjualan PT, fee per sesi dan per kelas."],
  promo: ["Promo & campaign", "Segmen member + email/WA klik."],
  cuti: ["Cuti, transfer & refund", "Pengajuan dengan pengecekan aturan otomatis."],
  persetujuan: ["Persetujuan", "Perubahan data, refund, diskon besar, perpanjangan PT."],
  maintenance: ["Maintenance alat", "Tiket kerusakan, vendor rekanan, jadwal, biaya."],
  produk: ["Produk & stok", "Master produk, stok, opname, impor dari template Excel."],
  laporan: ["Laporan", "Pendapatan per departemen, ekspor accounting, komisi."],
  reset: ["Reset data & go-live", "Hapus data contoh sebelum go-live, lalu kunci permanen."],
};

export default async function Soon({ params }: { params: Promise<{ slug: string }> }) {
  const { slug } = await params;
  const [title, desc] = INFO[slug] ?? ["Fitur berikutnya", ""];
  const who = await getWho();
  return (
    <main className="min-h-screen band flex items-center justify-center p-6">
      <div className="card max-w-md flex flex-col gap-3">
        <span className="pill bg-amber-100 text-amber-900 self-start">Fase 2 pembangunan</span>
        <h1 className="text-xl font-bold">{title}</h1>
        <p className="text-sm text-muted">{desc} Sudah ada di prototipe; sedang dibangun di aplikasi ini setelah fitur inti stabil.</p>
        <Link className="btn btn-primary self-start" href={homeFor(who)}>Kembali</Link>
      </div>
    </main>
  );
}
