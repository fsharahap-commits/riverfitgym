import Shell from "@/components/Shell";
import { ROLE_LABEL, ownerNav } from "@/lib/nav";
import { requireStaff } from "@/lib/who";

export default async function L({ children }: { children: React.ReactNode }) {
  const who = await requireStaff(["owner", "finance"]);
  return <Shell nav={ownerNav(who.role)} name={who.full_name} roleLabel={ROLE_LABEL[who.role]} gym={who.gym_name}>{children}</Shell>;
}
