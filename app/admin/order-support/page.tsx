import Link from "next/link";
import {redirect} from "next/navigation";
import {randomUUID} from "node:crypto";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import SubmitButton from "@/app/components/feedback/submit-button";
import "@/app/components/commercial.css";
import "@/app/components/settlement.css";

const route="/admin/order-support";
const views={open:"Open requests",history:"Resolved requests",payments:"Payment cases"} as const;
type View=keyof typeof views;
type Candidate={cancellation_ref:string;refund_ref:string;refund_amount:number};
type Case={id:string;order_id:string;line_id:string;title:string;sku:string;kind:string;units:number;reason:string;status:string;at:string;decision_at:string|null;review_ref:string|null;linked_cancellation:string|null;linked_refund:string|null;candidate:Candidate|null;return_review:ReturnReview|null;full_cancel_review:FullCancelReview|null};
type Routine={proposal_id:string|null;amount:string|null;status:string;can_propose:boolean;can_review:boolean;can_approve:boolean;proposal_evidence:string|null;review_evidence:string|null;reviewed_at:string|null;decision_ref:string|null};
type FullCancelReview=Routine&{fee:string|null;cancellation_ref:string|null;cancellation_evidence:string|null;refund_ref:string|null};
type ReturnReview=Routine&{inspection_ref:string|null;inspection_evidence:string|null;delivery_ref:string|null;refund_ref:string|null;credit_ref:string|null;net_credit:string|null};
type Payment={order_id:string;kind:"payment";status:string;at:string;currency:string;amount:string;refunded:string;remaining:string|null;payment_ref:string;event_ref:string;routine:Routine|null};
type Workspace={summary:Record<View,number>;rows:(Case|Payment)[]};
const names:Record<string,string>={cancel:"Cancellation",return:"Return",delivery_issue:"Delivery issue",change_of_mind:"Change of mind",wrong_item:"Wrong item",damaged:"Damaged",defective:"Defective",missing:"Missing",refund_due:"Refund due",overcharge_refund_due:"Duplicate charge",needs_reconciliation:"Needs reconciliation",open:"Open",resolved:"Resolved",declined:"Declined"};
const label=(x:string)=>names[x]??x.replaceAll("_"," ");
const money=(x:string|number)=>{const s=String(x);if(!/^\d+$/.test(s))return "—";const n=BigInt(s);return "₱"+(n/BigInt(100)).toLocaleString("en-PH")+"."+String(n%BigInt(100)).padStart(2,"0");};
const date=(x:string)=>new Intl.DateTimeFormat("en-PH",{dateStyle:"medium",timeStyle:"short",timeZone:"Asia/Manila"}).format(new Date(x))+" PHT";
async function resolve(form:FormData){"use server";
 await requireAdmin();const s=(k:string)=>String(form.get(k)??"").trim();const id=s("id"),cancel=s("cancel"),refund=s("refund"),evidence=s("evidence");
 if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)||!cancel||!refund||!evidence||evidence.length>200||form.get("confirmed")!=="yes")redirect(route+"?result=error");
 const db=await createClient();const {error}=await db.rpc("merch_resolve_matched_cancellation",{p_request:id,p_cancel:cancel,p_refund:refund,p_evidence:evidence});
 redirect(route+"?view="+(error?"open&result=error":"history&result=saved"));
}
async function reviewRefund(form:FormData){"use server";
 await requireAdmin();
 const s=(k:string)=>String(form.get(k)??"").trim();const op=s("op"),id=s("id"),evidence=s("evidence");
 const valid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
 if(!valid.test(id)||!evidence||evidence.length>200||form.get("confirmed")!=="yes"||!["propose","approve","decline"].includes(op))redirect(route+"?view=payments&result=error");
 const db=await createClient();
 if(op==="propose"&&(!valid.test(s("order"))||!s("payment")))redirect(route+"?view=payments&result=error");
 const out=op==="propose"?await db.rpc("merch_propose_duplicate_refund",{p_id:id,p_order:s("order"),p_payment:s("payment"),p_evidence:evidence}):await db.rpc("merch_review_duplicate_refund",{p_id:id,p_approved:op==="approve",p_evidence:evidence});
 redirect(route+"?view=payments&result="+(out.error?"error":"refund-saved"));
}
async function reviewReturn(form:FormData){"use server";
 await requireAdmin();
 const s=(k:string)=>String(form.get(k)??"").trim();const op=s("op"),id=s("id"),evidence=s("evidence");
 if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)||!evidence||evidence.length>200||form.get("confirmed")!=="yes"||!["propose","approve","decline"].includes(op))redirect(route+"?result=error");
 const db=await createClient();const out=op==="propose"?await db.rpc("merch_propose_return_refund",{p_request:id,p_evidence:evidence}):await db.rpc("merch_review_return_refund",{p_id:id,p_approved:op==="approve",p_evidence:evidence});
 redirect(route+"?view=open&result="+(out.error?"error":"refund-saved"));
}
async function reviewFullCancel(form:FormData){"use server";
 await requireAdmin();
 const s=(k:string)=>String(form.get(k)??"").trim();const op=s("op"),id=s("id"),evidence=s("evidence");
 if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)||!evidence||evidence.length>200||form.get("confirmed")!=="yes"||!["propose","approve","decline"].includes(op))redirect(route+"?result=error");
 const db=await createClient();const out=op==="propose"?await db.rpc("merch_propose_full_cancel",{p_request:id,p_evidence:evidence}):await db.rpc("merch_review_full_cancel",{p_id:id,p_approved:op==="approve",p_evidence:evidence});
 redirect(route+"?view=open&result="+(out.error?"error":"refund-saved"));
}
const returnLabels:Record<string,string>={eligible:"Eligible for routine return review",pending:"Awaiting independent finance review",approved:"Approved — refund pending",confirmed:"Return refund confirmed",declined:"Routine review declined — further assessment required",changed:"Evidence changed — requires reconciliation",credit_conflict:"Existing sales credit — independent reconciliation required",not_eligible:"Awaiting inspection or outside routine return scope"};
const refundLabels:Record<string,string>={eligible:"Eligible for routine review",pending:"Awaiting independent review",approved:"Approved — awaiting confirmed refund",confirmed:"Refund confirmed",declined:"Routine review declined",changed:"Evidence changed — requires reconciliation",not_eligible:"Outside routine duplicate-charge scope"};
export default async function Page({searchParams}:{searchParams:Promise<{view?:string;page?:string;result?:string}>}){
 await requireAdmin();const q=await searchParams;
 const view:View=typeof q.view==="string"&&Object.hasOwn(views,q.view)?q.view as View:"open";
 const page=typeof q.page==="string"&&/^\d{1,6}$/.test(q.page)?Math.max(1,Math.min(100000,Number(q.page))):1;
 const href=(v:View,p=1)=>route+"?"+new URLSearchParams({view:v,page:String(p)});
 const db=await createClient();const {data,error}=await db.rpc("merch_support_workspace",{p_view:view,p_page:page});
 const w:Workspace|null=!error&&data?.summary&&Array.isArray(data.rows)?data:null;
 return <main className="commercial settlement"><nav><Link href="/admin/orders">Orders</Link> / Support</nav><header><h1>Order support</h1><p>Customer requests and payment exceptions.</p><Link href="/admin/refund-exceptions">Exceptional payment review →</Link></header>
 {q.result&&<p role={q.result==="saved"||q.result==="refund-saved"?"status":"alert"}>{q.result==="saved"?"Cancellation resolved.":q.result==="refund-saved"?"Refund decision recorded.":"Could not save. Check current evidence and authority."}</p>}
 {!w?<p role="alert">Support records unavailable.</p>:<>
 <nav className="settlement-filters" aria-label="Support views">{(Object.keys(views) as View[]).map(v=><Link key={v} href={href(v)} aria-current={v===view?"page":undefined}>{views[v]} · {w.summary[v]}</Link>)}</nav>
 <section><h2>{views[view]}</h2>{!w.rows.length?<p role="status">No records in this view.</p>:w.rows.slice(0,25).map(r=>"event_ref" in r?<article key={r.event_ref}><header><div><h3>{label(r.status)}</h3><p>{date(r.at)}</p></div><strong>{r.currency==="PHP"?money(r.amount):r.currency+" "+r.amount+" minor units"}</strong></header>
 <p>Refund recorded: {r.currency==="PHP"?money(r.refunded):"See payment evidence"} · {r.remaining!==null?"Remaining refund: "+money(r.remaining):"Amount requires reconciliation"}</p><details><summary>Payment evidence</summary><p>{r.payment_ref}</p><p>{r.event_ref}</p></details><Link href={"/admin/orders?id="+r.order_id}>Open order</Link>
 {r.routine&&<div><p><strong>{refundLabels[r.routine.status]??"Review unavailable"}</strong>{r.routine.amount!==null&&" · "+money(r.routine.amount)}</p>
 {r.routine.proposal_evidence&&<details><summary>Review history</summary><p>Proposal evidence: {r.routine.proposal_evidence}</p>{r.routine.review_evidence&&<p>Finance evidence: {r.routine.review_evidence}</p>}{r.routine.reviewed_at&&<p>{date(r.routine.reviewed_at)}</p>}{r.routine.decision_ref&&<p>Decision reference: {r.routine.decision_ref}</p>}</details>}
 {r.routine.can_propose&&<details><summary>Propose full duplicate-charge refund</summary><form action={reviewRefund}><input type="hidden" name="id" value={randomUUID()}/><input type="hidden" name="op" value="propose"/><input type="hidden" name="order" value={r.order_id}/><input type="hidden" name="payment" value={r.payment_ref}/><p>Refund amount: {r.routine.amount!==null&&money(r.routine.amount)}</p><label>Verified duplicate-charge evidence<input name="evidence" required maxLength={200}/></label><label className="commercial-check"><input type="checkbox" name="confirmed" value="yes" required/>I verified the duplicate charge against the original payment.</label><SubmitButton pendingLabel="Submitting…">Submit for finance review</SubmitButton></form></details>}
 {r.routine.can_review&&r.routine.proposal_id&&<details><summary>Independent finance review</summary><form action={reviewRefund}><input type="hidden" name="id" value={r.routine.proposal_id}/><label>Decision<select name="op">{r.routine.can_approve&&<option value="approve">Approve exact refund</option>}<option value="decline">Decline routine refund</option></select></label><label>Independent verification evidence<input name="evidence" required maxLength={200}/></label><label className="commercial-check"><input type="checkbox" name="confirmed" value="yes" required/>I independently reviewed the original charge and duplicate payment.</label><SubmitButton pendingLabel="Recording…">Record decision</SubmitButton></form></details>}
 </div>}</article>:<article key={r.id}><header><div><h3>{r.title}</h3><small>{r.sku} · {label(r.kind)} · {r.units} units</small></div><strong>{label(r.status)}</strong></header><p>{label(r.reason)} · {date(r.at)}</p><Link href={"/admin/orders?id="+r.order_id}>Open order and fulfillment</Link>
 {r.decision_at&&<details><summary>Resolution evidence</summary><p>{date(r.decision_at)} · {r.review_ref}</p>{r.linked_cancellation&&<p>Cancellation: {r.linked_cancellation}</p>}{r.linked_refund&&<p>Refund: {r.linked_refund}</p>}</details>}
 {r.candidate&&r.status==="open"&&<details><summary>Review matched cancellation and refund</summary><form action={resolve}><input type="hidden" name="id" value={r.id}/><input type="hidden" name="cancel" value={r.candidate.cancellation_ref}/><input type="hidden" name="refund" value={r.candidate.refund_ref}/><dl className="settlement-details"><dt>Cancellation</dt><dd>{r.candidate.cancellation_ref}</dd><dt>Confirmed refund</dt><dd>{r.candidate.refund_ref}</dd><dt>Refund amount</dt><dd>{money(r.candidate.refund_amount)}</dd></dl><label>Review evidence reference<input name="evidence" maxLength={200} required/></label><label className="commercial-check"><input type="checkbox" name="confirmed" value="yes" required/>I checked the recorded cancellation and confirmed refund against this request.</label><SubmitButton pendingLabel="Recording…">Resolve request</SubmitButton></form></details>}
 {r.full_cancel_review&&<section aria-label="Full cancellation refund review"><p><strong>{r.full_cancel_review.status==="not_eligible"?"Full cancellation review requires exact warehouse evidence or further assessment":refundLabels[r.full_cancel_review.status]??"Review unavailable"}</strong>{r.full_cancel_review.amount!==null&&" · "+money(r.full_cancel_review.amount)}</p>
 {r.full_cancel_review.fee!==null&&<p>Includes original delivery fee: {money(r.full_cancel_review.fee)}</p>}
 {r.full_cancel_review.cancellation_ref&&<details><summary>Cancellation and refund evidence</summary><dl className="settlement-details"><dt>Warehouse cancellation</dt><dd>{r.full_cancel_review.cancellation_ref} · {r.full_cancel_review.cancellation_evidence}</dd>{r.full_cancel_review.proposal_evidence&&<><dt>Proposal</dt><dd>{r.full_cancel_review.proposal_evidence}</dd></>}{r.full_cancel_review.review_evidence&&<><dt>Finance review</dt><dd>{r.full_cancel_review.review_evidence}</dd></>}{r.full_cancel_review.decision_ref&&<><dt>Decision</dt><dd>{r.full_cancel_review.decision_ref}</dd></>}{r.full_cancel_review.refund_ref&&<><dt>Confirmed refund</dt><dd>{r.full_cancel_review.refund_ref}</dd></>}</dl></details>}
 {r.full_cancel_review.can_propose&&<details><summary>Propose full cancellation refund</summary><form action={reviewFullCancel}><input type="hidden" name="id" value={r.id}/><input type="hidden" name="op" value="propose"/><p>Refund the entire original charge, including delivery. No delivered sale or additional inventory movement.</p><label>Verified cancellation and payment evidence<input name="evidence" maxLength={200} required/></label><label className="commercial-check"><input type="checkbox" name="confirmed" value="yes" required/>I checked that the entire order was cancelled before dispatch.</label><SubmitButton pendingLabel="Submitting…">Submit for finance review</SubmitButton></form></details>}
 {r.full_cancel_review.can_review&&r.full_cancel_review.proposal_id&&<details><summary>Independent finance review</summary><form action={reviewFullCancel}><input type="hidden" name="id" value={r.full_cancel_review.proposal_id}/><label>Decision<select name="op">{r.full_cancel_review.can_approve&&<option value="approve">Approve full original charge</option>}<option value="decline">Decline routine review</option></select></label><label>Independent verification evidence<input name="evidence" maxLength={200} required/></label><label className="commercial-check"><input type="checkbox" name="confirmed" value="yes" required/>I independently checked the cancellation and original charge.</label><SubmitButton pendingLabel="Recording…">Record decision</SubmitButton></form></details>}
 </section>}
 {r.return_review&&<section aria-label="Return refund review"><p><strong>{returnLabels[r.return_review.status]??"Review unavailable"}</strong>{r.return_review.amount!==null&&" · "+money(r.return_review.amount)}</p>
 {r.return_review.inspection_ref&&<details><summary>Return and refund evidence</summary><dl className="settlement-details"><dt>Delivery</dt><dd>{r.return_review.delivery_ref}</dd><dt>Inspection</dt><dd>{r.return_review.inspection_ref} · {r.return_review.inspection_evidence}</dd>{r.return_review.proposal_evidence&&<><dt>Proposal</dt><dd>{r.return_review.proposal_evidence}</dd></>}{r.return_review.review_evidence&&<><dt>Finance review</dt><dd>{r.return_review.review_evidence}</dd></>}{r.return_review.decision_ref&&<><dt>Decision</dt><dd>{r.return_review.decision_ref}</dd></>}{r.return_review.refund_ref&&<><dt>Confirmed refund</dt><dd>{r.return_review.refund_ref}</dd></>}{r.return_review.net_credit!==null&&<><dt>Original net item credit</dt><dd>{money(r.return_review.net_credit)}</dd></>}{r.return_review.credit_ref&&<><dt>Posted sales credit</dt><dd>{r.return_review.credit_ref}</dd></>}</dl></details>}
 {r.return_review.can_propose&&<details><summary>Propose inspected-item refund</summary><form action={reviewReturn}><input type="hidden" name="id" value={r.id}/><input type="hidden" name="op" value="propose"/><p>Item refund: {r.return_review.amount!==null&&money(r.return_review.amount)}. Delivery fees excluded. Net item sales credit: {r.return_review.net_credit!==null?money(r.return_review.net_credit):"Unavailable"}. Credit posts only after confirmed refund.</p><label>Unused-goods inspection and eligibility evidence<input name="evidence" required maxLength={200}/></label><label className="commercial-check"><input type="checkbox" name="confirmed" value="yes" required/>I checked the returned units and eligible unused condition.</label><SubmitButton pendingLabel="Submitting…">Submit for finance review</SubmitButton></form></details>}
 {r.return_review.can_review&&r.return_review.proposal_id&&<details><summary>Independent finance review</summary><form action={reviewReturn}><input type="hidden" name="id" value={r.return_review.proposal_id}/><label>Decision<select name="op">{r.return_review.can_approve&&<option value="approve">Approve exact item refund</option>}<option value="decline">Decline routine review</option></select></label><label>Independent verification evidence<input name="evidence" maxLength={200} required/></label><label className="commercial-check"><input type="checkbox" name="confirmed" value="yes" required/>I independently checked the return evidence and original payment.</label><SubmitButton pendingLabel="Recording…">Record decision</SubmitButton></form></details>}
 </section>}
 </article>)}
 {(page>1||w.rows.length>25)&&<nav className="settlement-filters" aria-label="Support pages">{page>1&&<Link href={href(view,page-1)}>Previous</Link>}<span>Page {page}</span>{w.rows.length>25&&page<100000&&<Link href={href(view,page+1)}>Next</Link>}</nav>}
 </section></>}
 </main>;
}
