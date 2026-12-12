export const rp = (n: number | string | null | undefined) =>
  "Rp" + Math.round(Number(n ?? 0)).toLocaleString("id-ID");

const BULAN = ["Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des"];

export function tgl(d: string | Date | null | undefined) {
  if (!d) return "—";
  const x = typeof d === "string" ? new Date(d.length === 10 ? d + "T00:00:00" : d) : d;
  return `${x.getDate()} ${BULAN[x.getMonth()]} ${x.getFullYear()}`;
}

export function jam(d: string | null | undefined) {
  if (!d) return "—";
  return new Date(d).toLocaleTimeString("id-ID", { hour: "2-digit", minute: "2-digit", timeZone: "Asia/Jakarta" });
}

/** Tanggal hari ini di Asia/Jakarta, format YYYY-MM-DD */
export function todayJkt() {
  return new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Jakarta" }).format(new Date());
}

export function addDays(iso: string, n: number) {
  const d = new Date(iso + "T00:00:00Z");
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}

/** Akhir masa: mulai + N bulan − 1 hari (sama dengan aturan di database) */
export function endAfterMonths(iso: string, months: number) {
  if (!months) return iso;
  const d = new Date(iso + "T00:00:00Z");
  d.setUTCMonth(d.getUTCMonth() + months);
  d.setUTCDate(d.getUTCDate() - 1);
  return d.toISOString().slice(0, 10);
}

export const errMsg = (e: unknown) =>
  (e as { message?: string })?.message?.replace(/^.*?ERROR:\s*/, "") ?? "Terjadi kesalahan.";
