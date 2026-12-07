import {LocalPortalChrome} from "@/app/components/portal-chrome";
import {checkOrderPayment} from "@/app/portal/orders/payment-recovery";
import {xenditSandboxReady} from "@/lib/payments/xendit";
import Link from "next/link";
import {requireAdmin,requirePortal} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import {redirect,notFound} from "next/navigation";
import {continuePayment,requestOrderHelp} from "@/app/actions/orders";
import {checkoutReady} from "@/lib/payments/checkout";
import SubmitButton from "@/app/components/feedback/submit-button";
import StockWork from "./stock-work";
import {fulfillmentLabel,type FulfillmentSummary} from "@/lib/orders/fulfillment-summary";

export type OrderQuery={id?:string;page?:string;issue?:string;notice?:string};
type Event={kind:string;units:number;at:string;tracking?:string};
type Line={id:string;title:string;sku:string;quantity:number;price:number;events:Event[];requests:{kind:string;qty:number;status:string}[]};
type Order={id:string;state:string;fulfillment?:FulfillmentSummary;amount:number;fee:number;created:string;expires:string;paid:string|null;carrier:string;lines:Line[]|null;address:{recipient:string;street:string;municipality:string;postal:string}|null;refunds:{amount:number;at:string;line:string|null}[]|null};
const peso=(amount:number)=>new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"}).format(amount/100);
const time=(s:string)=>new Intl.DateTimeFormat("en-PH",{dateStyle:"medium",timeStyle:"short",timeZone:"Asia/Manila"}).format(new Date(s))+" PHT";
const labels:Record<string,string>={paid:"Paid",cancelled_refunded:"Cancelled · full refund confirmed",awaiting_payment:"Awaiting payment",expired:"Payment hold expired",refund_due:"Refund due",dispatch:"Dispatched",delivery:"Delivered",delivery_failed:"Delivery failed",cancel_unshipped:"Cancelled",return_inspected:"Return received and inspected",return_restock:"Return restored to stock"};
export default async function PhysicalOrders({admin,query}:{admin:boolean;query:OrderQuery}) {
 const path=admin?"/admin/orders":"/portal/orders";
 if(admin) await requireAdmin();else if((await requirePortal()).account.account_type!=="buyer") redirect("/portal");
 const db=await createClient();const id=query.id ?? null;
 if(id && !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) notFound();
 const page=query.page && /^[1-9]\d{0,4}$/.test(query.page)?Number(query.page):1;
 const {data,error}=await db.rpc("merch_order_records",{p_admin:admin,p_order:id,p_page:id?1:page});
 const orders:Order[]=data??[];const order=orders[0];
 if(id && !error && !order) notFound();
 const paymentCases=id && order ? await db.rpc("merch_order_payment_cases",{p_order:id,p_admin:admin}) : null;
 const cases: {outcome:string;at:string;amount:number;currency:string;refunded:number}[]=paymentCases?.data ?? [];
 return <main className={admin?"store-accounts":"sr-shell sp-panel"} data-dept="merch">
  {id?<Link className="sr-link" href={path}>Back to orders</Link>:!admin && <LocalPortalChrome><nav className="sp-nav" aria-label="Buyer navigation"><Link href="/portal">Shop</Link><Link href="/portal/bag">Bag</Link><Link href={path} aria-current="page">Orders</Link></nav></LocalPortalChrome>}
  <header className="store-heading"><h1>{id?"Order details":"Orders"}</h1>{admin&&<div><Link href="/admin/order-support">Order support</Link> · <Link href="/admin/payment-checks">Payment checks</Link></div>}</header>
  {error ? <p role="alert">Orders could not be loaded. <Link href={path+"?"+new URLSearchParams(id?{id}:{page:String(page)})}>Retry orders</Link></p> : !id ? <section className="sr-card">
   {orders.length===0 ? <p>{page===1?"No orders yet.":"No more orders."}</p>:<ul className="sr-list">{orders.slice(0,24).map(o=><li key={o.id} className="sr-list-item"><Link href={path+"?id="+o.id}>Order {o.id.slice(0,8)} · {time(o.created)}</Link><span>{labels[o.state]} · {peso(o.amount)}{fulfillmentLabel(o.state,o.fulfillment)&&<> · <strong>{fulfillmentLabel(o.state,o.fulfillment)}</strong></>}</span></li>)}</ul>}
   <nav className="sr-pages" aria-label="Order pages">{page>1&&<Link href={path+"?page="+(page-1)}>Previous</Link>}{orders.length>24 && <Link href={path+"?page="+(page+1)}>Next</Link>}</nav>
  </section> : <>
   {query.issue && <p role="alert">{query.issue==="payment"?"Payment could not be opened. Check the order before trying again.":"The change could not be saved. Check the quantity and current order state."}</p>}
   {query.notice && <p role="status">{query.notice==="payment-updated"?"Payment records refreshed. Check the order and any refund status.":query.notice==="payment-pending"?"Payment is still pending. Check the same order again.":query.notice==="payment-ended"?"The payment provider reports that this checkout ended. Payment is not confirmed. If you were charged, do not pay again; contact support.":query.notice==="payment-unavailable"?"Payment could not be verified. If you already paid, do not pay again; check later or contact support.":"Order updated."}</p>}
   <section className="sr-card"><h2>{fulfillmentLabel(order.state,order.fulfillment)??labels[order.state]}</h2><p>Payment status: {labels[order.state]}</p>{order.state==="paid"&&order.fulfillment&&<p>{order.fulfillment.ordered} ordered · {order.fulfillment.dispatched} dispatched · {order.fulfillment.delivered} delivered · {order.fulfillment.cancelled} cancelled</p>}<p>Order {order.id}</p><p>Total {peso(order.amount)} · Includes delivery of {peso(order.fee)}</p>
    {order.paid && <p>Payment receipt · {peso(order.amount)} received {time(order.paid)}</p>}
    {order.state==="awaiting_payment" && <p>Stock held until {time(order.expires)}.</p>}
    {!admin && ["awaiting_payment","expired"].includes(order.state)&&xenditSandboxReady()&&<form action={checkOrderPayment}><input type="hidden" name="order" value={order.id}/><SubmitButton pendingLabel="Checking payment…">Check payment status</SubmitButton></form>}
    {!admin && order.state==="awaiting_payment" && checkoutReady() && <form action={continuePayment}><input type="hidden" name="order" value={order.id}/><SubmitButton pendingLabel="Opening payment…">Continue payment</SubmitButton></form>}
    {order.state!=="cancelled_refunded" && order.address && <p>Deliver to {order.address.recipient}<br/>{order.address.street}, {order.address.municipality} {order.address.postal}</p>}
   </section>
   {paymentCases?.error && <p role="alert">Payment case details could not be loaded.</p>}
   {cases.length>0 && <section className="sr-card"><h2>Payment cases</h2>{cases.map((c,i)=><p key={i}>{c.refunded>=c.amount?"Refund confirmed":c.outcome==="needs_reconciliation"?"Payment needs reconciliation":"Refund due"} · {c.currency==="PHP"?peso(c.amount):c.currency+" payment"} · {time(c.at)}</p>)}</section>}
   {admin && order.state==="paid" && <StockWork order={order.id}/>}
   {order.lines?.map(l=>{
     const sum=(kind:string)=>l.events.filter(e=>e.kind===kind).reduce((n,e)=>n+e.units,0);
     const owed=Math.max(0,l.quantity-sum("delivery")-sum("cancel_unshipped"));
     return <section className="sr-card" key={l.id}><h2>{l.title}</h2><p>{l.quantity} × {peso(l.price)} · {l.sku}</p>
      {order.state==="paid" && <p>{owed} awaiting delivery · {sum("delivery")} delivered</p>}
      <ul>{l.events.map((e,i)=><li key={i}>{labels[e.kind]} · {e.units} · {time(e.at)}{e.tracking && " · "+order.carrier+" tracking "+e.tracking}</li>)}</ul>
      {l.requests.map((r,i)=><p key={i}>{r.kind.replaceAll("_"," ")} request · {r.qty} · {r.status}</p>)}
      {!admin && order.state==="paid" && <details><summary>Request help with this item</summary><form action={requestOrderHelp} className="sp-form">
       <input type="hidden" name="order" value={order.id}/><input type="hidden" name="line" value={l.id}/>
       <label>Request<select name="kind"><option value="cancel">Cancel unshipped units</option><option value="return">Return delivered units</option><option value="delivery_issue">Report a delivery issue</option></select></label>
       <label>Quantity<input type="number" name="quantity" min={1} max={l.quantity} defaultValue={1} required/></label>
       <label>Reason<select name="reason"><option value="change_of_mind">Change of mind</option><option value="wrong_item">Wrong item</option><option value="damaged">Damaged</option><option value="defective">Defective</option><option value="missing">Missing</option></select></label>
       <p>Request an unused change-of-mind return within seven days of delivery. Buyer pays return shipping for change of mind. The store covers wrong, damaged or defective goods.</p>
       <SubmitButton pendingLabel="Sending request…">Send request</SubmitButton></form></details>}
     </section>;
   })}
   {order.refunds?.length ? <section className="sr-card"><h2>Confirmed refunds</h2>{order.refunds.map((r,i)=><p key={i}>{peso(r.amount)} · {time(r.at)}</p>)}</section>:null}
  </>}
 </main>;
}
