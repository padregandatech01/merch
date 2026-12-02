import BlankWorkspace from "@/app/components/blank-workspace";
import { requirePortal } from "@/lib/auth/authorization";
import { accountLabels } from "@/lib/portal/config";

export default async function Layout() {
  const { account } = await requirePortal();
  return <BlankWorkspace accountType={accountLabels[account.account_type] ?? account.account_type} />;
}
