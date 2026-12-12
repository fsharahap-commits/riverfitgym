import Shell from "@/components/Shell";
import { MANAGER_NAV, ROLE_LABEL } from "@/lib/nav";
import { requireStaff } from "@/lib/who";

export default async function L({ children }: { children: React.ReactNode }) {
  const who = await requireStaff(["owner", "manager"]);
  return <Shell nav={MANAGER_NAV} name={who.full_name} roleLabel={ROLE_LABEL[who.role]} gym={who.gym_name}>{children}</Shell>;
}
