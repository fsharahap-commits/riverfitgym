import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";

export type Role = "owner" | "manager" | "finance" | "supervisor" | "cashier" | "trainer";
export type Who =
  | { kind: "staff"; role: Role; staff_id: string; gym_id: string; branch_id: string | null; full_name: string; gym_name: string }
  | { kind: "member"; person_id: string; gym_id: string; full_name: string; status: string; gym_name: string }
  | { kind: "none"; needs_setup?: boolean; email?: string; error?: string };

export async function getWho(): Promise<Who> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("app_whoami");
  if (error) return { kind: "none", error: error.message };
  if (!data) return { kind: "none" };
  return data as Who;
}

export function homeFor(who: Who): string {
  if (who.kind === "member") return "/member";
  if (who.kind === "none") return who.needs_setup ? "/setup" : "/belum-terdaftar";
  switch (who.role) {
    case "owner":
    case "finance":
      return "/owner";
    case "manager":
      return "/manager";
    case "trainer":
      return "/coach";
    default:
      return "/kasir";
  }
}

export async function requireStaff(roles: Role[]) {
  const who = await getWho();
  if (who.kind !== "staff" || !roles.includes(who.role)) redirect(homeFor(who));
  return who;
}

export async function requireMember() {
  const who = await getWho();
  if (who.kind !== "member") redirect(homeFor(who));
  return who;
}
