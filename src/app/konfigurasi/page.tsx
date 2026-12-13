export const dynamic = "force-dynamic";

export default function Konfigurasi() {
  const vars = [
    ["NEXT_PUBLIC_SUPABASE_URL", !!process.env.NEXT_PUBLIC_SUPABASE_URL, "https://<ref>.supabase.co"],
    ["NEXT_PUBLIC_SUPABASE_ANON_KEY", !!process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY, "Supabase → Project Settings → API Keys → publishable key"],
  ] as const;
  return (
    <main className="min-h-screen band flex items-center justify-center p-6">
      <div className="card max-w-lg flex flex-col gap-3">
        <h1 className="text-xl font-bold">Aplikasi belum tersambung ke Supabase</h1>
        <p className="text-sm text-muted">Isi variabel berikut di Vercel → Project → Settings → Environment Variables (centang Production, Preview, Development), lalu Redeploy.</p>
        <ul className="flex flex-col gap-2 text-sm">
          {vars.map(([k, ok, hint]) => (
            <li key={k} className="rounded-xl border border-line p-3">
              <code className="font-semibold">{k}</code> <span className={`pill ml-2 ${ok ? "bg-emerald-100 text-emerald-900" : "bg-red-100 text-red-900"}`}>{ok ? "terisi" : "belum diisi"}</span>
              <div className="text-muted mt-1">{hint}</div>
            </li>
          ))}
        </ul>
        <p className="text-xs text-muted">Variabel berawalan NEXT_PUBLIC_ dibaca saat build, jadi wajib Redeploy setelah diisi.</p>
      </div>
    </main>
  );
}
