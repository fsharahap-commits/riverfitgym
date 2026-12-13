"use client";
import { useCallback, useEffect, useState } from "react";
import { createClient } from "@/lib/supabase/client";

export type Product = { id: string; category: string; sku: string | null; name: string; unit: string; cost_price: number; sell_price: number; min_stock: number; is_active: boolean; stock: number };

export function useProducts(activeOnly = true) {
  const [list, setList] = useState<Product[]>([]);
  const [loaded, setLoaded] = useState(false);
  const load = useCallback(async () => {
    const sb = createClient();
    let q = sb.from("products").select("*").order("category").order("name");
    if (activeOnly) q = q.eq("is_active", true);
    const [{ data: ps }, { data: st }] = await Promise.all([q, sb.from("product_stock").select("product_id, stock")]);
    const m = new Map((st ?? []).map((s) => [s.product_id, s.stock as number]));
    setList(((ps as Omit<Product, "stock">[]) ?? []).map((p) => ({ ...p, stock: m.get(p.id) ?? 0 })));
    setLoaded(true);
  }, [activeOnly]);
  useEffect(() => { load(); }, [load]);
  return { list, loaded, reload: load };
}
