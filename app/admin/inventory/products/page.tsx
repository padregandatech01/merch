import Form from "next/form";
import Link from "next/link";
import {randomUUID} from "node:crypto";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import {integer,actions} from "@/lib/portal/procurement-operations";
import {decideProduct} from "./actions";
import "@/app/components/commercial.css";
type Row={id:string;sku:string;warehouse:string;title:string;category:string;price_centavos:number;net_centavos:number;accepted_lot:string;valid_until:string;revision:number;available:number;state:string};
const labels:Record<string,string>={ready:"Ready for publication",live:"Published",paused:"Paused",withdrawn:"Withdrawn",scheduled:"Future terms",expired:"Expired",superseded:"Superseded"};
const money=(n:number)=>new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"}).format(n/100);
export default async function Page({searchParams}:{searchParams:Promise<{q?:string;page?:string;result?:string}>}){
 await requireAdmin();const q=await searchParams,search=typeof q.q==="string"?q.q.trim().slice(0,160):"",p=integer(q.page,1,100000)??1;
 const db=await createClient(),r=await db.rpc("merch_product_queue",{p_query:search,p_page:p});const rows:Row[]|null=!r.error&&Array.isArray(r.data)?r.data:null;
 const href=(n:number)=>"/admin/inventory/products?"+new URLSearchParams({q:search,page:String(n)});
 return <main className="commercial"><nav><Link href="/admin/inventory">Stock explorer</Link> · <Link href="/admin/inventory/intake">Accepted stock intake</Link> · <Link href="/admin/inventory/shipping">Shipping rates</Link> / Products</nav><h1>Product publication</h1><p>Publish approved product terms against actual available stock, pause sales or withdraw a listing.</p>
 {q.result&&<p role={q.result==="saved"?"status":"alert"}>{q.result==="saved"?"Product decision recorded.":"Could not save. Review the current product revision, approved terms and stock."}</p>}
 <Form action="" scroll={false}><label>Search product or SKU<input name="q" maxLength={160} defaultValue={search}/></label><button>Search</button></Form>
 {!rows?<p role="alert">Product records unavailable.</p>:!rows.length?<p>No matching approved product terms. Review accepted stock and finance evidence first.</p>:rows.slice(0,24).map(x=><article key={x.id}><header><h2>{x.title}</h2><strong>{labels[x.state]??"Unavailable"}</strong></header><p>{x.sku} · {x.category} · {x.warehouse}</p><p>{money(x.price_centavos)} retail · {money(x.net_centavos)} net · {x.available} available units</p><p>Accepted lot: {x.accepted_lot} · Revision {x.revision}</p><p>Terms expire {new Intl.DateTimeFormat("en-PH",{dateStyle:"medium",timeStyle:"short",timeZone:"Asia/Manila"}).format(new Date(x.valid_until))} PHT</p>
 {actions(x.state,x.available).map(op=><details key={op}><summary>{op==="publish"?"Publish or resume":op==="pause"?"Pause sales":"Withdraw product"}</summary><form action={decideProduct}><input type="hidden" name="terms" value={x.id}/><input type="hidden" name="revision" value={x.revision}/><input type="hidden" name="action" value={op}/><input type="hidden" name="key" value={randomUUID()}/><label>Decision reason or evidence<input name="reason" maxLength={240} required/></label><label className="commercial-check"><input type="checkbox" name="confirmed" value="yes" required/>Confirm this exact approved product revision and decision.</label><button>Record decision</button></form></details>)}</article>)}
 {rows&&(p>1||rows.length>24)&&<nav aria-label="Product pages">{p>1&&<Link href={href(p-1)}>Previous</Link>} · Page {p} · {rows.length>24&&p<100000&&<Link href={href(p+1)}>Next</Link>}</nav>}</main>;
}
