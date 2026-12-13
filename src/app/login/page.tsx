"use client";
import Image from "next/image";
import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";
import { errMsg } from "@/lib/format";

const T = {
  en: { welcome: "Welcome to", login: "LOGIN", email: "Email", pass: "Password", submit: "Submit", link: "Email me a login link", usePass: "Use password", sent: "Check your email and open the login link.", hint: "Staff and members sign in with the email registered at River Fit.", journey: "Start your fitness journey with us" },
  id: { welcome: "Selamat datang di", login: "MASUK", email: "Email", pass: "Kata sandi", submit: "Masuk", link: "Kirim link masuk ke email", usePass: "Pakai kata sandi", sent: "Cek email Anda dan buka link masuk.", hint: "Staf dan member masuk dengan email yang terdaftar di River Fit.", journey: "Mulai perjalanan kebugaran Anda bersama kami" },
};

export default function Login() {
  const router = useRouter();
  const [lang, setLang] = useState<"en" | "id">("en");
  const [mode, setMode] = useState<"link" | "pass">("link");
  const [email, setEmail] = useState("");
  const [pass, setPass] = useState("");
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const t = T[lang];

  useEffect(() => {
    const e = new URLSearchParams(window.location.search).get("error");
    if (e) setMsg({ ok: false, text: e });
  }, []);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setMsg(null);
    const supabase = createClient();
    try {
      if (mode === "pass") {
        const { error } = await supabase.auth.signInWithPassword({ email, password: pass });
        if (error) throw error;
        router.replace("/");
        router.refresh();
      } else {
        const { error } = await supabase.auth.signInWithOtp({
          email,
          options: { emailRedirectTo: `${window.location.origin}/auth/callback` },
        });
        if (error) throw error;
        setMsg({ ok: true, text: t.sent });
      }
    } catch (err) {
      const m = errMsg(err);
      setMsg({ ok: false, text: /rate limit/i.test(m) ? "Batas kirim email Supabase tercapai (beberapa email per jam). Tunggu sekitar 1 jam, atau masuk dengan kata sandi." : /invalid login credentials/i.test(m) ? "Email atau kata sandi salah. Belum pernah membuat kata sandi? Masuk lewat link email, lalu buat kata sandi di menu Akun." : m });
    } finally {
      setBusy(false);
    }
  }

  return (
    <main className="relative min-h-screen flex items-center justify-center p-6" style={{ background: "linear-gradient(rgba(5,10,30,.55),rgba(5,10,30,.55)), url(/img/login-bg.jpg) center/cover no-repeat, #0e1b45" }}>
      <div className="absolute top-4 right-4 flex gap-1 rounded-full bg-black/40 p-1 text-xs font-semibold">
        {(["en", "id"] as const).map((l) => (
          <button key={l} onClick={() => setLang(l)} className={`rounded-full px-3 py-1.5 ${lang === l ? "bg-white text-navy" : "text-white"}`}>{l.toUpperCase()}</button>
        ))}
      </div>
      <form onSubmit={submit} className="w-full max-w-sm rounded-3xl border border-white/30 bg-white/20 p-7 text-white backdrop-blur-md shadow-2xl flex flex-col gap-4">
        <Image src="/img/logo.png" alt="River Fit" width={110} height={121} className="mx-auto" priority />
        <div className="text-center">
          <div className="text-sm">{t.welcome} RIVER FIT</div>
          <h1 className="font-[family-name:var(--font-display)] text-4xl font-bold tracking-wide text-sun">{t.login}</h1>
        </div>
        <label className="field">
          {t.email}
          <input className="input text-ink" type="email" required autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} />
        </label>
        {mode === "pass" && (
          <label className="field">
            {t.pass}
            <input className="input text-ink" type="password" required autoComplete="current-password" value={pass} onChange={(e) => setPass(e.target.value)} />
          </label>
        )}
        <button className="btn bg-sun text-navy" disabled={busy}>{busy ? "…" : mode === "pass" ? t.submit : t.link}</button>
        <button type="button" onClick={() => setMode(mode === "pass" ? "link" : "pass")} className="text-sm underline text-white/90">
          {mode === "pass" ? t.link : t.usePass}
        </button>
        {msg && <div role="status" className={`rounded-xl px-3 py-2 text-sm font-semibold ${msg.ok ? "bg-emerald-100 text-emerald-900" : "bg-red-100 text-red-900"}`}>{msg.text}</div>}
        <p className="text-xs text-white/80 text-center">{t.hint}</p>
      </form>
      <div className="absolute bottom-5 right-6 hidden md:block font-[family-name:var(--font-display)] text-2xl font-bold text-white/90">{t.journey}</div>
    </main>
  );
}
