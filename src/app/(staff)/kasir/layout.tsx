import Shell from "@/components/Shell";
import { KASIR_NAV, MANAGER_NAV, ROLE_LABEL, ownerNav } from "@/lib/nav";
import { requireStaff } from "@/lib/who";

export default async function L({ children }: { children: React.ReactNode }) {
  const who = await requireStaff(["owner", "manager", "supervisor", "cashier"]);
  const nav = who.role === "owner" ? [...KASIR_NAV.slice(0, 1), ...ownerNav("owner").slice(0, 1)] : who.role === "manager" ? [...KASIR_NAV.slice(0, 1), ...MANAGER_NAV.slice(0, 1)] : KASIR_NAV;
  return <Shell nav={nav} name={who.full_name} roleLabel={ROLE_LABEL[who.role]} gym={who.gym_name}>{children}</Shell>;
}
