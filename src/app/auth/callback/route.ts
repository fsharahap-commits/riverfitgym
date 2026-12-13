import { NextResponse } from "next/server";
import { createClient } from "@/lib/supabase/server";

export async function GET(request: Request) {
  const { searchParams, origin } = new URL(request.url);
  const code = searchParams.get("code");
  const errDesc = searchParams.get("error_description");
  if (errDesc) return NextResponse.redirect(`${origin}/login?error=${encodeURIComponent(errDesc)}`);
  if (code) {
    const supabase = await createClient();
    const { error } = await supabase.auth.exchangeCodeForSession(code);
    if (error) {
      const hint = /verifier|code challenge/i.test(error.message)
        ? "Link masuk harus dibuka di browser yang sama dengan tempat Anda meminta link. Minta link baru dari browser ini, atau pakai kata sandi."
        : error.message;
      return NextResponse.redirect(`${origin}/login?error=${encodeURIComponent(hint)}`);
    }
  }
  return NextResponse.redirect(`${origin}/`);
}
