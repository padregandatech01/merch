import BlankWorkspace from "@/app/components/blank-workspace";
import { requireSupplierIdentity } from "@/lib/supplier-relations";
import { accountLabels } from "@/lib/portal/config";

export default async function Layout() {
  const { account } = await requireSupplierIdentity();
  return <BlankWorkspace accountType={accountLabels[account.account_type] ?? account.account_type} />;
}
