import Link from "next/link";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import {closedMonths,coveredHistory} from "@/lib/insights";
import InsightSeries from "@/app/components/insight-series";
import "./bi.css";
const reports=[
 ["/admin/finance-cube","Approved financial OLAP","Slice, compare and drill into approved monthly evidence"],
 ["/admin/inventory","Closing inventory","Stock by SKU and warehouse; one closing day"],
 ["/admin/reports/commercial?subject=profit","Daily gross profit","Delivered sales, credits and matched cost"],
 ["/admin/reports/commercial?subject=buyers","Highest-spending buyers","Verified net delivered spend"],
 ["/admin/accounts?view=analysis","Account analysis","Current account counts and cohorts"],
 ["/admin/supplier-activity","Supplier activity","Invitation and application activity"]
] as const;
export default async function Page(){
 await requireAdmin();const db=await createClient();const {data,error}=await db.rpc("merch_bi_closed_months");const history=coveredHistory(closedMonths(),error?null:data);
 return <main className="retail-intelligence"><header><p>MERCHANDISE / COMMERCIAL INTELLIGENCE</p><h1>Stock &amp; sales intelligence</h1><p><Link href="/admin/reporting">Reporting periods</Link> · <Link href="/admin/investigations">Investigations</Link></p><p>Explore inventory, delivered sales and supplier performance.</p></header>
 <nav className="bi-report-links" aria-label="Business questions">{reports.map(([href,title,description])=><Link key={href} href={href}><strong>{title}</strong><span>{description}</span></Link>)}</nav>
 {error?<p role="alert">Monthly report service is unavailable. Existing report explorers remain accessible.</p>:history.some(h=>h.value===null)?<p role="status">Some closed months lack current approved evidence. <Link href="/admin/reporting">Review reporting periods</Link>.</p>:null}
 <InsightSeries title="Delivered units (reconciled monthly evidence)" history={history} explore="/admin/finance-cube"/>
 <p>Operational account, supply and order actions remain separate from analytical results.</p></main>;
}
