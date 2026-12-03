import Link from "next/link";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import {sourceRows,sourceStatus} from "@/lib/reporting/source-release-status";
import "./reporting.css";
import {closedMonths} from "@/lib/insights";
const reports=[["merch_inventory_daily","Inventory","/admin/inventory"],["merch_sales_monthly","Sales","/admin/reports/commercial"]] as const;
export default async function Page(){await requireAdmin();const db=await createClient();const [{data,error},review]=await Promise.all([db.rpc("department_report_release_status"),db.rpc("finance_release_review",{p_month:closedMonths().at(-1)})]);const rows=sourceRows(error?null:data,reports.map(r=>r[0]));
 return <main className="release-workspace"><nav aria-label="Breadcrumb"><Link href="/admin/reports">Intelligence</Link> / Reporting</nav><h1>Reporting</h1>{!review.error&&<Link href="/admin/reporting/finance">Finance review</Link>}<h2>Source releases</h2>{!rows?<p role="alert">Release status unavailable.</p>:<div className="release-table-wrap"><table><thead><tr><th>Report</th><th>Closed period</th><th>Local approval</th><th>Revision</th><th>Source cutoff (PHT)</th></tr></thead><tbody>{reports.map(([id,label,href])=>{const row=rows.find(r=>r.dataset===id);return <tr key={id}><td><Link href={href}>{label}</Link></td><td>{row?.period??"—"}</td><td>{sourceStatus(row)}</td><td>{row?.revision??"—"}</td><td>{row?.through_time?new Date(row.through_time).toLocaleString("en-PH",{timeZone:"Asia/Manila"}):"—"}</td></tr>})}</tbody></table></div>}<p className="release-note">HQ publication is checked separately.</p></main>;
}
