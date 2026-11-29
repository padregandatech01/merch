import { requireAdmin } from "@/lib/auth/authorization";
import { createClient } from "@/lib/supabase/server";
import Explorer from "./explorer";
import { questions, type Measure, type Snapshot, type Selection } from "@/lib/admin/stock-matrix";

type Query = Record<string, string | string[] | undefined>;
function page(value: Query[string]) {
  return typeof value === "string" && /^[1-9]\d{0,6}$/.test(value) ? Number(value) : 1;
}

export default async function InventoryPage({searchParams}: {searchParams: Promise<Query>}) {
  await requireAdmin();
  const q = await searchParams;
  const candidateDay = typeof q.day === "string" && /^\d{4}-\d{2}-\d{2}$/.test(q.day) ? q.day : "";
  const timestamp = candidateDay ? Date.parse(candidateDay+"T00:00:00Z") : NaN;
  const day = Number.isFinite(timestamp) && new Date(timestamp).toISOString().slice(0,10)===candidateDay ? candidateDay : "";
  const measure = typeof q.measure === "string" && Object.hasOwn(questions,q.measure)
    ? q.measure as Measure : "available";
  const selection: Selection = {
    day, measure, rows:q.rows==="warehouse" ? "warehouse" : "sku",
    sku:typeof q.sku==="string" ? q.sku.slice(0,160) : "",
    warehouse:typeof q.warehouse==="string" ? q.warehouse.slice(0,160) : "",
    rowPage:page(q.rowPage), colPage:page(q.colPage),
  };
  const db = await createClient();
  const result = await db.rpc("merch_inventory_snapshot",{
    p_day:day || null,p_sku:selection.sku || null,p_warehouse:selection.warehouse || null,
  });
  if (result.error || !result.data) throw new Error("Warehouse inventory could not be loaded.");
  return <main className="store-accounts"><header className="store-heading"><div><h1>Warehouse inventory</h1></div></header>
    <Explorer selection={selection} data={result.data as Snapshot}/>
  </main>;
}
