import { redirect } from "next/navigation";
import { getWho, homeFor } from "@/lib/who";

export default async function Home() {
  redirect(homeFor(await getWho()));
}
