"use client";
import Image from "next/image";
import Link from "next/link";
import { usePathname } from "next/navigation";
import SignOut from "./SignOut";

export type NavItem = { href: string; label: string; soon?: boolean };
export type NavGroup = { group: string; items: NavItem[] };

export default function Shell({ nav, name, roleLabel, gym, children }: { nav: NavGroup[]; name: string; roleLabel: string; gym: string; children: React.ReactNode }) {
  const path = usePathname();
  const current = nav.flatMap((g) => g.items).filter((i) => path === i.href || path.startsWith(i.href + "/")).sort((a, b) => b.href.length - a.href.length)[0];
  return (
    <div className="min-h-screen md:flex">
      <aside className="bg-navy text-[#d5dcf0] md:w-64 md:min-h-screen md:sticky md:top-0 flex md:flex-col">
        <div className="flex items-center gap-3 px-5 py-4">
          <Image src="/img/logo.png" alt="River Fit" width={40} height={44} />
          <div className="leading-tight">
            <div className="font-[family-name:var(--font-display)] text-xl font-bold text-white">RIVER FIT</div>
            <div className="text-xs text-[#9daad0]">{gym}</div>
          </div>
        </div>
        <nav className="hidden md:flex flex-1 flex-col px-3 pb-4 overflow-y-auto">
          {nav.map((g) => (
            <div key={g.group}>
              <div className="px-3 pt-4 pb-1.5 text-[11px] font-bold tracking-wider text-[#7f8db8]">{g.group}</div>
              {g.items.map((i) => {
                const on = current?.href === i.href;
                return (
                  <Link key={i.href} href={i.href} aria-current={on ? "page" : undefined}
                    className={`flex items-center gap-2.5 rounded-lg px-3 py-2.5 text-sm font-medium ${on ? "bg-brand text-white" : "hover:bg-white/5"}`}>
                    <span className={`h-2 w-2 rounded-full ${on ? "bg-sun" : "bg-[#3b4c85]"}`} />
                    <span className="flex-1">{i.label}</span>
                    {i.soon && <span className="text-[10px] font-bold text-[#7f8db8]">FASE 2</span>}
                  </Link>
                );
              })}
            </div>
          ))}
          <div className="mt-auto flex items-center gap-3 border-t border-[#22336a] px-2 pt-4">
            <div className="flex h-9 w-9 items-center justify-center rounded-full bg-sun font-bold text-navy">{name.slice(0, 1).toUpperCase()}</div>
            <div className="flex-1 text-sm leading-tight"><strong className="text-white">{name}</strong><br /><span className="text-[#9daad0]">{roleLabel}</span></div>
          </div>
          <Link href="/akun" className="mt-3 rounded-lg px-3 py-2 text-sm text-[#9daad0] hover:bg-white/5">Kata sandi</Link>
          <SignOut className="rounded-lg px-3 py-2 text-left text-sm text-[#9daad0] hover:bg-white/5" />
        </nav>
        <details className="md:hidden ml-auto self-center pr-4">
          <summary className="cursor-pointer rounded-lg bg-white/10 px-3 py-2 text-sm text-white">Menu</summary>
          <div className="absolute right-3 z-20 mt-2 w-64 rounded-xl bg-navy p-2 shadow-xl">
            {nav.flatMap((g) => g.items).map((i) => (
              <Link key={i.href} href={i.href} className="block rounded-lg px-3 py-2 text-sm hover:bg-white/10">{i.label}{i.soon ? " · fase 2" : ""}</Link>
            ))}
            <SignOut className="block w-full rounded-lg px-3 py-2 text-left text-sm text-[#9daad0]" />
          </div>
        </details>
      </aside>
      <div className="flex-1 min-w-0">
        <header className="band px-6 py-6 md:px-8">
          <h1 className="font-[family-name:var(--font-display)] text-3xl font-bold tracking-wide text-sun">{current?.label ?? "River Fit"}</h1>
        </header>
        <main className="p-4 md:p-8">{children}</main>
      </div>
    </div>
  );
}
