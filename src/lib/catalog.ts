"use client";
import { useEffect, useState } from "react";
import { createClient } from "@/lib/supabase/client";

export type MPkg = { id: string; name: string; duration_months: number; price: number; registration_fee: number; is_active: boolean; allow_freeze: boolean };
export type APkg = { id: string; category: "pt" | "kelas" | "lain"; name: string; duration_months: number | null; sessions: number | null; class_type: string | null; price: number; is_active: boolean };
export type Trainer = { id: string; full_name: string };

export function useCatalog() {
  const [m, setM] = useState<MPkg[]>([]);
  const [a, setA] = useState<APkg[]>([]);
  const [trainers, setTrainers] = useState<Trainer[]>([]);
  const [loaded, setLoaded] = useState(false);
  useEffect(() => {
    const sb = createClient();
    Promise.all([
      sb.from("membership_packages").select("*").eq("is_active", true).order("duration_months"),
      sb.from("addon_packages").select("*").eq("is_active", true).in("category", ["pt", "kelas"]).order("category").order("price"),
      sb.from("staff").select("id, full_name").eq("role", "trainer").eq("is_active", true).order("full_name"),
    ]).then(([x, y, z]) => { setM((x.data as MPkg[]) ?? []); setA((y.data as APkg[]) ?? []); setTrainers((z.data as Trainer[]) ?? []); setLoaded(true); });
  }, []);
  return { m, a, trainers, loaded };
}

export const METHODS = [
  ["tunai", "Tunai"],
  ["qris_statis", "QRIS statis"],
  ["transfer", "Transfer bank"],
  ["edc", "EDC"],
] as const;

export function addonLabel(p: APkg) {
  if (p.category === "pt") return `${p.name} · ${p.sessions} sesi`;
  return `${p.name} · ${p.sessions ? p.sessions + "x" : "unlimited"} ${p.class_type ?? ""}`;
}
