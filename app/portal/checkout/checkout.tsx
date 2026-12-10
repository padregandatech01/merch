"use client";
import {useActionState} from "react";
import {reviewDelivery,placeOrder} from "@/app/actions/orders";
import SubmitButton from "@/app/components/feedback/submit-button";
const peso=(value:number)=>new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"}).format(value/100);

export default function Checkout({revision,mode}:{revision:number;mode:"school-demo"|"online"}) {
 const [state,action,pending]=useActionState(reviewDelivery,{});
 const quote=state.quote;
 return <>
  {!quote && <form action={action} className="sp-form">{mode==="school-demo"?<p>No real payment or delivery will occur.</p>:<><h2>Delivery address</h2>
   <label>Recipient name<input name="recipient" required autoComplete="shipping name" minLength={2} maxLength={80}/></label>
   <label>Street and barangay<input name="street" required autoComplete="shipping street-address" minLength={4} maxLength={200}/></label>
   <label>Philippine postal code<input name="postal" required inputMode="numeric" pattern="[0-9]{4}" maxLength={4} autoComplete="shipping postal-code"/></label>
   </>}
   <input type="hidden" name="revision" value={revision}/>{state.message && <p role="alert">{state.message}</p>}
   <button disabled={pending}>{pending ? "Checking total…" : mode==="school-demo"?"Review order":"Review delivery and total"}</button></form>}
  {quote && <section><h2>Confirm your order</h2>
   {mode==="school-demo"?<p>Simulated transaction — no actual charge.</p>:<p>{quote.recipient}<br/>{quote.street}, {quote.municipality} {quote.postal_code}</p>}
   <dl className="sr-facts"><div><dt>Items</dt><dd>{peso(quote.items_centavos)}</dd></div>
    <div><dt>Delivery{mode==="online"?" · "+quote.carrier:""}</dt><dd>{peso(quote.delivery_centavos)}</dd></div>
    <div><dt>Total</dt><dd>{peso(quote.amount_centavos)}</dd></div></dl>
   <form action={placeOrder}><input type="hidden" name="quote" value={quote.quote_id}/><input type="hidden" name="mode" value={mode}/><SubmitButton pendingLabel="Reserving stock…">{mode==="school-demo"?"Confirm simulated order":"Reserve and pay"} {peso(quote.amount_centavos)}</SubmitButton></form>
   <a className="sr-link" href="/portal/checkout">{mode==="school-demo"?"Review again":"Change delivery address"}</a></section>}
 </>;
}
