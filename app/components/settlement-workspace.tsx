import Link from "next/link";
import {redirect} from "next/navigation";
import {requireAdmin,requireSupplierPortal} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import "./commercial.css";
import "./settlement.css";

const statuses={all:"All records",awaiting_transfer:"Awaiting transfer",awaiting_reconciliation:"Awaiting reconciliation",reconciled:"Reconciled",no_payment:"No payment required",mismatch:"Needs investigation"} as const;
type Status=keyof typeof statuses;
type Summary={accepted_count:number;payable:string;awaiting_transfer:string;awaiting_reconciliation:string;reconciled:string;mismatch_amount:string;mismatch_count:number;transfer_count:number;reconciliation_count:number;reconciled_count:number;no_payment_count:number};
type Row={id:string;request_id:string;title:string;stage:string;contract_ref:string;subject:string;quantity:number;accepted_units:number;invoice_ref:string;acceptance_ref:string;accepted_at:string;payable:string;status:Exclude<Status,"all">;supplier_name:string|null;supplier_role:string|null;executed_at:string|null;confirmed_at:string|null;reconciled_at:string|null;execution_provider:string|null;execution_ref:string|null;payment_provider:string|null;reconciliation_ref:string|null;execution_amount:string|null;paid_amount:string|null;can_execute:boolean;can_reconcile:boolean};
type Data={staff:boolean;summary:Summary;rows:Row[]};
type Params={status?:string;page?:string;delivery?:string;result?:string};
const idPattern=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const money=(value:string|null)=>{if(value===null||!/^\d+$/.test(value))return "—";const n=BigInt(value);return "₱"+(n/BigInt(100)).toLocaleString("en-PH")+"."+String(n%BigInt(100)).padStart(2,"0");};
const date=(v:string|null)=>v?new Intl.DateTimeFormat("en-PH",{dateStyle:"medium",timeStyle:"medium",timeZone:"Asia/Manila"}).format(new Date(v))+" PHT":"—";
const label=(s:string)=>s==="wholesale"?"Wholesale":s==="sample"?"Sample":s==="bulk"?"Bulk manufacture":s.replaceAll("_"," ");
async function save(form:FormData){"use server";
 await requireAdmin();
 const get=(k:string)=>String(form.get(k)??"").trim();
 const delivery=get("delivery"),op=get("op"),evidence=get("evidence");
 const path="/admin/settlements?"+new URLSearchParams({delivery:idPattern.test(delivery)?delivery:""});
 if(!idPattern.test(delivery)||form.get("confirmed")!=="yes"||!evidence||evidence.length>300||!["execute","reconcile"].includes(op))redirect(path+"&result=error");
 const db=await createClient();
 // Read the current exact, authorized record again; never trust hidden amounts or transfer identifiers.
 const {data,error}=await db.rpc("commercial_settlement_workspace",{p_status:"all",p_page:1,p_delivery:delivery});
 const r:Row|undefined=!error&&data?.staff&&Array.isArray(data.rows)?data.rows[0]:undefined;
 if(!r||r.id!==delivery||!/^\d+$/.test(r.payable)||!Number.isSafeInteger(Number(r.payable)))redirect(path+"&result=error");
 if(op==="execute"){
   const provider=get("provider"),at=get("at");
   if(!r.can_execute||!provider||provider.length>300||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2})?$/.test(at))redirect(path+"&result=error");
   const out=await db.rpc("commercial_record_execution",{p_delivery:delivery,p_amount:Number(r.payable),p_provider:provider,p_evidence:evidence,p_at:at+"+08:00"});
   redirect(path+"&result="+(out.error?"error":"saved"));
 }
 if(!r.can_reconcile||!r.execution_provider||!r.executed_at||r.execution_amount!==r.payable)redirect(path+"&result=error");
 const out=await db.rpc("commercial_confirm_payment",{p_delivery:delivery,p_amount:Number(r.payable),p_provider:r.execution_provider,p_evidence:evidence,p_at:r.executed_at});
 redirect(path+"&result="+(out.error?"error":"saved"));
}
export default async function Settlement({staff,params}:{staff:boolean;params:Params}){
 if(staff)await requireAdmin();else await requireSupplierPortal();
 const path=staff?"/admin/settlements":"/portal/settlements";
 const status:Status=typeof params.status==="string"&&Object.hasOwn(statuses,params.status)?params.status as Status:"all";
 const page=typeof params.page==="string"&&/^\d{1,6}$/.test(params.page)?Math.min(100000,Math.max(1,Number(params.page))):1;
 const delivery=typeof params.delivery==="string"&&idPattern.test(params.delivery)?params.delivery:null;
 const href=(s:Status,p=1,d=delivery)=>path+"?"+new URLSearchParams({status:s,page:String(p),...(d?{delivery:d}:{})});
 const db=await createClient();
 const {data,error}=await db.rpc("commercial_settlement_workspace",{p_status:status,p_page:page,p_delivery:delivery});
 const w:Data|null=!error&&data?.staff===staff&&data.summary&&Array.isArray(data.rows)?data:null;
 const summary=w?.summary,rows=w?.rows.slice(0,25)??[];
 return <main className="commercial settlement"><nav><Link href={staff?"/admin/contracts":"/portal/contracts"}>Contracts</Link> / Settlements</nav>
 <header><h1>{staff?"Procurement settlements":"My settlements"}</h1><p>Accepted wholesale and manufacturing invoices.</p></header>
 {staff&&params.result&&<p role={params.result==="error"?"alert":"status"}>{params.result==="saved"?"Settlement evidence recorded.":"Unable to save. Review current authority and evidence."}</p>}
 {delivery&&<p><Link href={href("all",1,null)}>Show all settlements</Link> · Selected delivery</p>}
 {!w||!summary?<p role="alert">Settlement records unavailable.</p>:<>
 <section aria-label="Settlement balances"><h2>Current balances</h2><p>{summary.accepted_count.toLocaleString("en-PH")} accepted delivery records · {money(summary.payable)} total payable</p>
 <div className="settlement-balances">{([["Awaiting transfer",summary.awaiting_transfer,summary.transfer_count],["Awaiting reconciliation",summary.awaiting_reconciliation,summary.reconciliation_count],["Reconciled",summary.reconciled,summary.reconciled_count]] as const).map(([title,amount,count])=><div key={title}><small>{title}</small><strong>{money(amount)}</strong><small>{count} records</small></div>)}</div>
 {summary.mismatch_count>0&&<p role="alert">{summary.mismatch_count} records require investigation · {money(summary.mismatch_amount)} payable not classified as reconciled.</p>}
 </section>
 <section><h2>{staff?"Settlement queue":"Payment history"}</h2><nav className="settlement-filters" aria-label="Settlement status">{(Object.keys(statuses) as Status[]).map(s=><Link href={href(s)} key={s} aria-current={s===status?"page":undefined}>{statuses[s]}</Link>)}</nav>
 {!rows.length?<p role="status">{summary.accepted_count===0?"No accepted delivery invoices recorded.":"No records match this status."}</p>:rows.map(r=><article key={r.id} className="settlement-record"><header><div><h3>{r.title}</h3><small>{label(r.stage)}{staff&&r.supplier_name?" · "+r.supplier_name:""}</small></div><div className="settlement-amount"><strong>{money(r.payable)}</strong><span>{statuses[r.status]}</span></div></header>
 <p>Invoice {r.invoice_ref} · {r.accepted_units}/{r.quantity} units accepted</p>
 <details><summary>Invoice and payment details</summary><dl className="settlement-details"><dt>Contract</dt><dd>{r.contract_ref}</dd><dt>Delivery</dt><dd>{r.subject}</dd><dt>Acceptance</dt><dd>{r.acceptance_ref}</dd><dt>Accepted at</dt><dd>{date(r.accepted_at)}</dd>{r.executed_at&&<><dt>Transfer recorded for</dt><dd>{date(r.executed_at)}</dd></>}{r.status==="reconciled"&&<><dt>Reconciled amount</dt><dd>{money(r.paid_amount)}</dd><dt>Reconciliation recorded</dt><dd>{date(r.reconciled_at)}</dd></>}{staff&&r.execution_provider&&<><dt>Provider reference</dt><dd>{r.execution_provider}</dd><dt>Execution evidence</dt><dd>{r.execution_ref}</dd><dt>Executed amount</dt><dd>{money(r.execution_amount)}</dd></>}{staff&&r.reconciliation_ref&&<><dt>Reconciliation evidence</dt><dd>{r.reconciliation_ref}</dd></>}</dl></details>
 {staff&&r.can_execute&&<details><summary>Record external transfer</summary><form action={save}><input type="hidden" name="op" value="execute"/><input type="hidden" name="delivery" value={r.id}/><p>Exact accepted payable: <strong>{money(r.payable)}</strong></p><label>Provider transfer reference<input name="provider" maxLength={300} required/></label><label>External transfer evidence<input name="evidence" maxLength={300} required/></label><label>Actual transfer time (PHT)<input name="at" type="datetime-local" step="1" required/></label><label className="commercial-check"><input type="checkbox" name="confirmed" value="yes" required/>I confirm this transfer was executed externally for the exact accepted payable.</label><button>Record transfer evidence</button></form></details>}
 {staff&&r.can_reconcile&&<details><summary>Reconcile external transfer</summary><form action={save}><input type="hidden" name="op" value="reconcile"/><input type="hidden" name="delivery" value={r.id}/><dl className="settlement-details"><dt>Provider reference</dt><dd>{r.execution_provider}</dd><dt>Exact amount</dt><dd>{money(r.execution_amount)}</dd><dt>Transfer time</dt><dd>{date(r.executed_at)}</dd></dl><label>Independent bank/provider reconciliation evidence<input name="evidence" maxLength={300} required/></label><label className="commercial-check"><input type="checkbox" name="confirmed" value="yes" required/>I independently matched these exact transfer details against the provider evidence.</label><button>Confirm reconciliation</button></form></details>}
 {r.status==="mismatch"&&<p>Payment status requires investigation. No settlement action is available for this record.</p>}
 </article>)}
 {(page>1||w.rows.length>25)&&<nav className="settlement-filters" aria-label="Settlement pages">{page>1&&<Link href={href(status,page-1)}>Previous</Link>}<span>Page {page}</span>{w.rows.length>25&&page<100000&&<Link href={href(status,page+1)}>Next</Link>}</nav>}
 </section></>}
 </main>;
}
