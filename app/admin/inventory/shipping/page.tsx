import Link from "next/link";
import {randomUUID} from "node:crypto";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import {integer} from "@/lib/portal/procurement-operations";
import {shippingActions} from "@/lib/portal/shipping-rates";
import SubmitButton from "@/app/components/feedback/submit-button";
import {recordRate} from "./actions";
import "@/app/components/commercial.css";
type Rate={id:string;postal_code:string;municipality:string;warehouse:string;carrier:string;provider:string;fee_centavos:number;max_units:number;valid_from:string;valid_until:string;carrier_ref:string;review_evidence:string|null;revocation_reason:string|null;mine:boolean;state:string;can_decide:boolean;can_revoke:boolean};
const states:Record<string,string>={pending:"Awaiting finance review",active:"Available at checkout",scheduled:"Scheduled",expired:"Expired",rejected:"Rejected",revoked:"Revoked",inconsistent:"Review required"};
const messages:Record<string,string>={proposed:"Proposal recorded. Independent finance approval is required.",approved:"Shipping rate approved.",rejected:"Proposal rejected.",revoke:"Rate revoked for new checkout. Existing orders are unchanged.",error:"Record not saved. Review current delegation, exact evidence, validity and overlapping coverage."};
const money=(n:number)=>new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"}).format(n/100);
const time=(v:string)=>new Intl.DateTimeFormat("en-PH",{dateStyle:"medium",timeStyle:"short",timeZone:"Asia/Manila"}).format(new Date(v))+" PHT";
export default async function Page({searchParams}:{searchParams:Promise<{page?:string;result?:string}>}){
 await requireAdmin();const q=await searchParams,p=integer(q.page,1,100000)??1,db=await createClient(),r=await db.rpc("merch_shipping_rate_workspace",{p_page:p});
 const w:{warehouses:string[];rows:Rate[];legacy_rates:number}|null=!r.error&&Array.isArray(r.data?.warehouses)&&Array.isArray(r.data?.rows)?r.data:null;
 return <main className="commercial">
 <nav><Link href="/admin/inventory">Warehouse inventory</Link> · <Link href="/admin/inventory/products">Products</Link> / Delivery coverage</nav><h1>Shipping rates</h1>
 {q.result&&<p role={q.result==="error"?"alert":"status"}>{messages[q.result]??messages.error}</p>}
 {!w?<p role="alert">Shipping rate workspace unavailable.</p>:<>
 {w.legacy_rates>0&&<p>{w.legacy_rates} historical rates require their original reviewed operator workflow.</p>}
 <section><h2>New carrier rate</h2>{w.warehouses.length?<details><summary>Propose shipping coverage</summary><form action={recordRate}>
 <input type="hidden" name="op" value="propose"/><input type="hidden" name="id" value={randomUUID()}/>
 <label>Warehouse<select name="warehouse" required defaultValue=""><option value="" disabled>Choose warehouse</option>{w.warehouses.map(x=><option key={x}>{x}</option>)}</select></label>
 <label>Postal code<input name="postal" inputMode="numeric" pattern="[0-9]{4}" minLength={4} maxLength={4} required/></label>
 <label>Municipality<input name="municipality" maxLength={120} required/></label><label>Carrier<input name="carrier" maxLength={120} required/></label>
 <label>Payment provider<select name="provider" required><option value="xendit">Xendit</option><option value="paymongo">PayMongo</option></select></label>
 <label>Delivery fee (PHP)<input name="fee" inputMode="decimal" required placeholder="0.00"/></label><label>Maximum units per order<input name="units" type="number" min="1" max="100000" required/></label>
 <label>Valid from (PHT)<input type="datetime-local" name="from" required/></label><label>Valid until, exclusive (PHT)<input type="datetime-local" name="until" required/></label>
 <label>Actual carrier quotation / agreement reference<input name="carrierRef" maxLength={240} required/></label>
 <label className="commercial-check"><input type="checkbox" name="confirmed" value="yes" required/>Confirm carrier service, fee, postal coverage and quantity limits against actual evidence.</label><SubmitButton pendingLabel="Recording proposal…">Submit proposal</SubmitButton></form></details>:<p>No current warehouse delegation for rate proposals.</p>}</section>
 <section><h2>Review and coverage</h2>{!w.rows.length?<p>No shipping rate proposals have been recorded.</p>:w.rows.slice(0,25).map(x=><article key={x.id}>
 <header><h3>{x.municipality} · {x.postal_code}</h3><strong>{states[x.state]??"Unavailable"}</strong></header>
 <p>{x.warehouse} · {x.carrier} · {x.provider==="xendit"?"Xendit":"PayMongo"}</p><p>{money(x.fee_centavos)} per order · up to {x.max_units} units</p><p>{time(x.valid_from)} — {time(x.valid_until)}</p>
 <details><summary>Evidence</summary><p>Carrier reference: {x.carrier_ref}</p>{x.review_evidence&&<p>Finance review: {x.review_evidence}</p>}{x.revocation_reason&&<p>Revocation: {x.revocation_reason}</p>}</details>
 {x.state==="pending"&&x.mine&&<p>A separate finance reviewer must decide this proposal.</p>}
 {shippingActions(x).map(op=><details key={op}><summary>{op==="approved"?"Approve exact rate":op==="rejected"?"Reject proposal":"Revoke shipping coverage"}</summary><form action={recordRate}><input type="hidden" name="id" value={x.id}/><input type="hidden" name="op" value={op}/><label>{op==="revoke"?"Revocation reason":"Independent finance evidence"}<input name="evidence" required maxLength={240}/></label><label className="commercial-check"><input type="checkbox" name="confirmed" value="yes" required/>{op==="revoke"?"Stop new quotes using this rate; do not change existing orders.":"Confirm this exact carrier, scope, fee and validity decision."}</label><SubmitButton pendingLabel="Recording decision…">Record decision</SubmitButton></form></details>)}
 </article>)}</section>{(p>1||w.rows.length>25)&&<nav aria-label="Shipping rates pages">{p>1&&<Link href={"/admin/inventory/shipping?page="+(p-1)}>Previous</Link>} · Page {p} · {w.rows.length>25&&p<100000&&<Link href={"/admin/inventory/shipping?page="+(p+1)}>Next</Link>}</nav>}</>}
 </main>;
}
