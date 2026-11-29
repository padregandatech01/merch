import Link from "next/link";
import { ArrowUpRight, Factory, Users, Warehouse } from "lucide-react";
import { requireAdmin } from "@/lib/auth/authorization";

const sections = [
  { href: "/admin/inventory", icon: Warehouse, title: "Warehouse inventory", description: "Check daily stock, reservations and carrying value by product and warehouse." },
  { href: "/admin/relations", icon: Factory, title: "Supplier workspace", description: "Review submissions, invite suppliers and follow conversations." },
  { href: "/admin/accounts", icon: Users, title: "Account access", description: "Find buyers and suppliers, manage sign-in and review account activity." },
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
