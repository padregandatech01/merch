import Link from "next/link";
import { requireAdmin } from "@/lib/auth/authorization";
import { createClient } from "@/lib/supabase/server";

const measures = {
  on_hand: "On hand", reserved: "Reserved", quarantined: "Quarantined",
  available: "Available", value: "Carrying value (PHP)",
} as const;
type Measure = keyof typeof measures;
type Cell = {sku: string; warehouse: string; value: string | null} & Record<Exclude<Measure,"value">, number>;
type Snapshot = {day: string | null; skus: string[] | null; warehouses: string[] | null; rows: Cell[] | null};
type Query = {day?: string; sku?: string; warehouse?: string; measure?: string; rows?: string};

function display(value: bigint, money: boolean) {
  if (!money) return value.toLocaleString("en-PH");
  return "₱" + (value / BigInt(100)).toLocaleString("en-PH") + "." + String(value % BigInt(100)).padStart(2,"0");
}

export default async function InventoryPage({searchParams}: {searchParams: Promise<Query>}) {
  await requireAdmin();
  const q = await searchParams;
  const day = typeof q.day === "string" && /^\d{4}-\d{2}-\d{2}$/.test(q.day) ? q.day : null;
  const sku = typeof q.sku === "string" ? q.sku.slice(0,160) : "";
  const warehouse = typeof q.warehouse === "string" ? q.warehouse.slice(0,160) : "";
  const measure: Measure = q.measure && Object.hasOwn(measures,q.measure) ? q.measure as Measure : "on_hand";
  const row = q.rows === "warehouse" ? "warehouse" : "sku";
  const column = row === "warehouse" ? "sku" : "warehouse";
  const db = await createClient();
  const result = await db.rpc("merch_inventory_snapshot",{p_day:day,p_sku:sku || null,p_warehouse:warehouse || null});
  const data: Snapshot | null = result.error ? null : result.data;
  const cells = data?.rows ?? [];
  const rowKeys = [...new Set(cells.map(c=>c[row]))].sort();
  const columns = [...new Set(cells.map(c=>c[column]))].sort();
  const byRow = new Map<string,Map<string,Cell>>();
  for (const cell of cells) {
    if (!byRow.has(cell[row])) byRow.set(cell[row],new Map());
    byRow.get(cell[row])!.set(cell[column],cell);
  }
  function focus(axis: "sku" | "warehouse", member: string) {
    return "/admin/inventory?" + new URLSearchParams({day:data?.day ?? "",sku,warehouse,measure,rows:row,[axis]:member});
  }
  return <main className="store-accounts">
    <header className="store-heading"><div><h1>Warehouse inventory</h1><p>Closing stock by product and warehouse, in Philippine time.</p></div></header>
    <section className="store-list-card"><form className="sr-filter">
      <label>Snapshot day<input type="date" name="day" defaultValue={data?.day ?? day ?? ""}/></label>
      <label>Product<select name="sku" defaultValue={sku}><option value="">All SKUs</option>{data?.skus?.map(v=><option key={v}>{v}</option>)}</select></label>
      <label>Warehouse<select name="warehouse" defaultValue={warehouse}><option value="">All warehouses</option>{data?.warehouses?.map(v=><option key={v}>{v}</option>)}</select></label>
      <label>Measure<select name="measure" defaultValue={measure}>{Object.entries(measures).map(([k,v])=><option key={k} value={k}>{v}</option>)}</select></label>
      <label>Rows<select name="rows" defaultValue={row}><option value="sku">Product</option><option value="warehouse">Warehouse</option></select></label>
      <button>Apply</button><Link href="/admin/inventory">Reset</Link>
    </form>
    {!data ? <p role="alert">Inventory could not be loaded.</p> : cells.length === 0 ?
      <p>No reviewed stock snapshot is available for this selection.</p> :
      <div style={{overflowX:"auto"}}><table><caption>{measures[measure]} at the close of {data.day}</caption>
        <thead><tr><th scope="col">{row === "sku" ? "Product" : "Warehouse"}</th>{columns.map(c=><th scope="col" key={c}><Link href={focus(column,c)}>{c}</Link></th>)}</tr></thead>
        <tbody>{rowKeys.map(r=><tr key={r}><th scope="row"><Link href={focus(row,r)}>{r}</Link></th>{columns.map(c=>{
          const value = byRow.get(r)?.get(c)?.[measure];
          return <td key={c}>{value == null ? "Unavailable" : display(BigInt(value),measure==="value")}</td>;
        })}</tr>)}</tbody></table></div>}
    </section>
  </main>;
}
