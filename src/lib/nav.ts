import type { NavGroup } from "@/components/Shell";
import type { Role } from "./who";

export const ROLE_LABEL: Record<Role, string> = {
  owner: "Admin / owner", manager: "Manager", finance: "Finance", supervisor: "Supervisor", cashier: "Kasir", trainer: "Coach / PT",
};

const soon = (slug: string, label: string) => ({ href: `/segera/${slug}`, label, soon: true });

export const KASIR_NAV: NavGroup[] = [
  { group: "MENU KASIR", items: [
    { href: "/kasir", label: "Dashboard" },
    { href: "/kasir/checkin", label: "Check-in & check-out" },
    { href: "/kasir/member-baru", label: "Member baru" },
    { href: "/kasir/jual-paket", label: "Jual PT & kelas" },
    { href: "/kasir/pos", label: "Kasir POS" },
    { href: "/kasir/opname", label: "Opname stok" },
    { href: "/kasir/shift", label: "Shift & kas" },
  ]},
  { group: "BERIKUTNYA", items: [soon("trial", "Trial"), soon("wa", "WA klik hari ini"), soon("lapor", "Lapor kerusakan alat"), soon("ubah", "Ajukan perubahan data")] },
];

export const MANAGER_NAV: NavGroup[] = [
  { group: "MANAGER", items: [
    { href: "/manager", label: "Klien PT & kelas" },
    { href: "/kasir/jual-paket", label: "Jual PT & kelas" },
  ]},
  { group: "BERIKUTNYA", items: [soon("kelas", "Jadwal kelas"), soon("komisi", "Komisi & insentif"), soon("promo", "Promo & campaign"), soon("cuti", "Cuti, transfer & refund")] },
  { group: "OPERASIONAL", items: [{ href: "/kasir", label: "Meja depan" }] },
];

export function ownerNav(role: Role): NavGroup[] {
  if (role === "finance") return [{ group: "FINANCE", items: [{ href: "/owner", label: "Dashboard" }, { href: "/owner/transaksi", label: "Transaksi & pembayaran" }] }];
  return [
    { group: "OWNER", items: [
      { href: "/owner", label: "Dashboard" },
      { href: "/owner/transaksi", label: "Transaksi & pembayaran" },
      { href: "/owner/pengguna", label: "Pengguna & hak akses" },
    ]},
    { group: "MASTER DATA", items: [
      { href: "/owner/paket", label: "Paket & harga" },
      { href: "/owner/produk", label: "Produk & stok" },
      { href: "/owner/member", label: "Member" },
    ]},
    { group: "BERIKUTNYA", items: [soon("persetujuan", "Persetujuan"), soon("maintenance", "Maintenance alat"), soon("laporan", "Laporan"), soon("reset", "Reset data & go-live")] },
    { group: "OPERASIONAL", items: [{ href: "/kasir", label: "Meja depan" }, { href: "/manager", label: "Manager" }] },
  ];
}
