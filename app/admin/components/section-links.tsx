"use client";

import { PackageCheck, ChartNoAxesColumn, LayoutDashboard, Warehouse, Users, Factory } from "lucide-react";
import Link from "@/app/components/workspace-link";
import { usePathname } from "next/navigation";
import { departmentId } from "@/lib/portal/config";
import styles from "./supplier-tabs.module.css";

const supplierViews = [
  { href: "/admin/relations", label: "Invitations & Messages" },
  { href: "/admin/onboarding", label: "Applications" },
  { href: "/admin/supply-work", label: "Supply submissions" },
  { href: "/admin/contracts", label: "Contracts" },
  { href: "/admin/settlements", label: "Settlements" },
  { href: "/admin/supplier-activity", label: "Activity" },
] as const;

function within(path: string, href: string) {
  return path === href || path.startsWith(href + "/");
}

function activeSupplierView(path: string) {
  if (within(path, "/admin/onboarding/invite")) return supplierViews[0];
  return supplierViews.find(view => within(path, view.href));
}

export default function SectionLinks({ homeLabel }: { homeLabel: string }) {
  const path = usePathname();
  return (
    <>
      <Link href="/admin" aria-current={path === "/admin" ? "page" : undefined}><LayoutDashboard aria-hidden="true"/>{homeLabel}</Link>
      <Link href="/admin/orders" aria-current={(within(path,"/admin/orders")||within(path,"/admin/order-support")||within(path,"/admin/payment-checks")||within(path,"/admin/refund-exceptions")) ? "location" : undefined}><PackageCheck aria-hidden="true"/>Orders</Link>
      <Link href="/admin/accounts" aria-current={within(path, "/admin/accounts") ? "page" : undefined}><Users aria-hidden="true"/>Accounts</Link>
      <Link href="/admin/inventory" aria-current={within(path, "/admin/inventory") ? "page" : undefined}><Warehouse aria-hidden="true"/>Inventory</Link>
      <Link href="/admin/reports" aria-current={(within(path,"/admin/reports")||within(path,"/admin/finance-cube")||within(path,"/admin/reporting")||within(path,"/admin/investigations")||within(path,"/admin/disclosure-review")) ? "location" : undefined}><ChartNoAxesColumn aria-hidden="true"/>Intelligence</Link>
      <Link href={supplierViews[0].href} aria-current={activeSupplierView(path) ? "page" : undefined}><Factory aria-hidden="true"/>Suppliers</Link>
    </>
  );
}

export function SupplierTabs() {
  const active = activeSupplierView(usePathname());
  if (!active) return null;

  return (
    <nav className={styles.tabs} data-dept={departmentId} aria-label="Suppliers">
      {supplierViews.map(view => (
        <Link key={view.href} href={view.href} aria-current={active === view ? "page" : undefined}>{view.label}</Link>
      ))}
    </nav>
  );
}


export function MobileMenu() {
  const pathname=usePathname();
  return <details className="merch-mobile-menu" key={pathname}><summary>Menu</summary>
    <nav aria-label="Store navigation"><SectionLinks homeLabel="Store overview"/></nav></details>;
}
