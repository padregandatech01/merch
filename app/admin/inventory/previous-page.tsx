import Link from "next/link";
import { requireAdmin } from "@/lib/auth/authorization";
import { createClient } from "@/lib/supabase/server";
import Explorer from "./explorer";
import { type Snapshot } from "@/lib/admin/stock-matrix";
import {readSelection,type Query} from "@/lib/admin/inventory-selection";

export default async function InventoryPage({searchParams}: {searchParams: Promise<Query>}) {
  await requireAdmin();
  const selection=readSelection(await searchParams);
  const db = await createClient();
  const result = await db.rpc("merch_inventory_snapshot",{
    p_day:selection.day || null,p_sku:selection.sku || null,p_warehouse:selection.warehouse || null,
  });
  if (result.error || !result.data) throw new Error("Warehouse inventory could not be loaded.");
  return <main className="store-accounts"><header className="store-heading"><div><h1>Warehouse inventory</h1></div></header>
    <nav><Link href="/admin/inventory/products">Product publication</Link> · <Link href="/admin/inventory/intake">Accepted stock intake</Link> · <Link href="/admin/inventory/shipping">Shipping rates</Link></nav>
    <Explorer selection={selection} data={result.data as Snapshot}/>
  </main>;
}
