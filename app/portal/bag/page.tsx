import { redirect } from "next/navigation";
import { requirePortal } from "@/lib/auth/authorization";
import CustomerCatalog from "@/app/components/customer-catalog";

export default async function Bag({ searchParams }: {searchParams: Promise<{q?: string; page?: string}>}) {
  const {user,account} = await requirePortal();
  if (account.account_type !== "buyer") redirect("/portal");
  const params = await searchParams;
  return <CustomerCatalog id={user.id} displayName={account.display_name} query={params.q} page={params.page} bagView/>;
}
