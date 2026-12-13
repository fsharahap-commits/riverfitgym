import Image from "next/image";
import Link from "next/link";
import SignOut from "./SignOut";

export default function MobileFrame({ title, sub, children }: { title: string; sub?: string; children: React.ReactNode }) {
  return (
    <div className="min-h-screen bg-soft">
      <header className="band px-5 pt-6 pb-8 text-white">
        <div className="mx-auto flex max-w-md items-center gap-3">
          <Image src="/img/logo.png" alt="River Fit" width={40} height={44} />
          <div className="flex-1">
            <div className="font-[family-name:var(--font-display)] text-2xl font-bold text-sun">{title}</div>
            {sub && <div className="text-sm text-white/80">{sub}</div>}
          </div>
          <Link href="/akun" className="rounded-lg bg-white/15 px-3 py-1.5 text-sm">Sandi</Link>
          <SignOut className="rounded-lg bg-white/15 px-3 py-1.5 text-sm" />
        </div>
      </header>
      <main className="mx-auto -mt-4 flex max-w-md flex-col gap-4 px-4 pb-10">{children}</main>
    </div>
  );
}
