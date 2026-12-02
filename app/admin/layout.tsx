import BlankWorkspace from "@/app/components/blank-workspace";
import { requireAdmin } from "@/lib/auth/authorization";

export default async function Layout() {
  await requireAdmin();
  return <BlankWorkspace accountType="Department admin" />;
}
