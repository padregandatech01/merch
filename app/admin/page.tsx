import Link from "next/link";
import { ArrowUpRight, ChartNoAxesColumn, Factory, Users, Warehouse, Package, PackageCheck } from "lucide-react";
import { requireAdmin } from "@/lib/auth/authorization";

const sections = [
  {href:"/admin/products",icon:Package,title:"Products",description:"Manage product publication and images."},
  {href:"/admin/orders",icon:PackageCheck,title:"Orders",description:"Review orders and fulfillment."},
  { href: "/admin/inventory", icon: Warehouse, title: "Stock", description: "Check daily stock, reservations and carrying value by product and warehouse." },
  { href: "/admin/relations", icon: Factory, title: "Suppliers", description: "Review submissions, invite suppliers and follow conversations." },
  { href: "/admin/reports", icon: ChartNoAxesColumn, title: "Reports", description: "Explore closing stock, supplier activity and account totals." },
  { href: "/admin/accounts", icon: Users, title: "Accounts", description: "Find buyers and suppliers, manage sign-in and review account activity." },
];

export default async function AdminHome() {
  await requireAdmin();
  return <main className="store-accounts retail-overview">
    <header className="store-heading"><div><h1>Store overview</h1></div></header>
    <div className="retail-tasks">{sections.map(({ href, icon: Icon, title, description }) =>
      <Link href={href} className="retail-task" key={href}><Icon aria-hidden="true"/>
        <h2>{title}</h2><p>{description}</p><ArrowUpRight aria-hidden="true" className="task-arrow"/>
      </Link>)}</div>
  </main>;
}
