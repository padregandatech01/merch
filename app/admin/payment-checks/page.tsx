import Link from "next/link";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import "@/app/components/commercial.css";
import "@/app/components/settlement.css";
const route="/admin/payment-checks";
type Row={order_id:string;provider:string;live:boolean;session_id:string|null;amount:string;created_at:string;source_state:string;category:string};
const labels:Record<string,string>={missing_source:"Missing purchase",terms_mismatch:"Terms mismatch",unbound:"Request ID missing",awaiting_confirmation:"Awaiting confirmation",recorded:"Source no longer pending"};
const money=(s:string)=>/^\d+$/.test(s)?"₱"+(BigInt(s)/BigInt(100)).toLocaleString("en-PH")+"."+String(BigInt(s)%BigInt(100)).padStart(2,"0"):"—";
export default async function Page({searchParams}:{searchParams:Promise<{view?:string;page?:string}>}){
 await requireAdmin();const q=await searchParams;const view=q.view==="all"?"all":"attention";
 const page=/^[1-9]\d{0,5}$/.test(q.page??"")?Math.min(100000,Number(q.page)):1;
 const href=(v:string,p=1)=>route+"?"+new URLSearchParams({view:v,page:String(p)});
 const db=await createClient();const {data,error}=await db.rpc("checkout_reconciliation_queue",{p_view:view,p_page:page});
 const w=!error&&Array.isArray(data?.rows)?data as {attention:number;total:number;rows:Row[]}:null;
 return <main className="commercial settlement"><header><div><h1>Order payment checks</h1><Link href="/admin/orders">Back to orders</Link></div><Link href={href(view,page)}>Refresh</Link></header>
 {!w?<p role="alert">{error?.code==="42501"?"Payment or finance permission is required.":"Payment checks are unavailable."}</p>:<>
 <nav className="settlement-filters" aria-label="Payment filters"><Link href={href("attention")} aria-current={view==="attention"?"page":undefined}>Needs attention · {w.attention}</Link><Link href={href("all")} aria-current={view==="all"?"page":undefined}>All claims · {w.total}</Link></nav>
 <section>{!w.rows.length?<p>No {view==="attention"?"unresolved checkout claims":"checkout claims"} on this page.</p>:w.rows.slice(0,25).map(r=><article key={r.order_id}><header><div><h3>{labels[r.category]??"Needs review"}</h3><small>{r.provider} · {r.live?"Live":"Test"}</small></div><div className="settlement-amount"><strong>{money(r.amount)}</strong><span>{r.source_state.replaceAll("_"," ")}</span></div></header><dl className="settlement-details"><dt>Purchase</dt><dd>{r.order_id}</dd><dt>Request ID</dt><dd>{r.session_id??"Not recorded"}</dd><dt>Claimed</dt><dd>{new Date(r.created_at).toLocaleString("en-PH",{dateStyle:"medium",timeStyle:"short",timeZone:"Asia/Manila"})} PHT</dd></dl><Link href={"/admin/orders?id="+r.order_id}>Order details</Link></article>)}</section>
 <nav className="settlement-filters" aria-label="Payment pages">{page>1&&<Link href={href(view,page-1)}>Previous</Link>}<span>Page {page}</span>{w.rows.length>25&&page<100000&&<Link href={href(view,page+1)}>Next</Link>}</nav></>}
 </main>;
}
