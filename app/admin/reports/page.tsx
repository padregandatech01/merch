import Link from "next/link";
import {requireAdmin} from "@/lib/auth/authorization";
const reports = [
  ["/admin/finance-release","Finance release","Review a monthly merchandise sales packet for HQ."],
  ["/admin/reports/commercial?subject=buyers","Highest-spending buyers","Compare delivered item sales after approved credits."],
  ["/admin/reports/commercial?subject=profit","Daily gross profit","Review net item sales and matched costs for a Manila day."],
  ["/admin/inventory","Closing stock","Available, reserved and quarantined stock by product and warehouse."],
  ["/admin/supplier-activity","Supplier activity","Invitation, application and account activity."],
  ["/admin/accounts?view=analysis","Account analysis","Account totals by registration date, role and access status."],
] as const;
export default async function Reports() {
  await requireAdmin();
  return <main className="store-accounts"><header className="store-heading"><h1>Reports</h1></header>
    <ul className="merch-report-list">{reports.map(([href,title,description])=><li key={href}><Link href={href}>{title}</Link><p>{description}</p></li>)}</ul>
  </main>;
}
