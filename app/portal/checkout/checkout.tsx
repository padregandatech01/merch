"use client";
import {useActionState} from "react";
import {reviewDelivery,placeOrder} from "@/app/actions/orders";
import SubmitButton from "@/app/components/feedback/submit-button";
const peso=(value:number)=>new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"}).format(value/100);

export default function Checkout({revision,school=false}:{revision:number;school?:boolean}) {
 const [state,action,pending]=useActionState(reviewDelivery,{});
 const quote=state.quote;
 return <>
  {!quote && <form action={action} className="sp-form retail-address"><h2>{school?"Classroom delivery":"Delivery address"}</h2>
   {school?<p>No real address, payment or physical shipment is required for this classroom simulation.</p>:<>
   <label>Recipient name<input name="recipient" required autoComplete="shipping name" minLength={2} maxLength={80}/></label>
   <label>Street and barangay<input name="street" required autoComplete="shipping street-address" minLength={4} maxLength={200}/></label>
   <label>Philippine postal code<input name="postal" required inputMode="numeric" pattern="[0-9]{4}" maxLength={4} autoComplete="shipping postal-code"/></label>
   </>}
   <input type="hidden" name="school" value={school?"yes":"no"}/><input type="hidden" name="revision" value={revision}/>{state.message && <p role="alert">{state.message}</p>}
   <button disabled={pending}>{pending ? "Checking delivery…" : "Review delivery and total"}</button></form>}
  {quote && <section className="retail-order-review"><div className="retail-delivery-review"><h2>Confirm your order</h2>
   <p>{quote.recipient}<br/>{quote.street}, {quote.municipality} {quote.postal_code}</p>
   <a className="sr-link" href="/portal/checkout">{school?"Review again":"Change delivery address"}</a></div><div className="retail-order-total"><h2>Order total</h2><dl className="sr-facts"><div><dt>Items</dt><dd>{peso(quote.items_centavos)}</dd></div>
    <div><dt>Delivery · {quote.carrier}</dt><dd>{peso(quote.delivery_centavos)}</dd></div>
    <div><dt>Total</dt><dd>{peso(quote.amount_centavos)}</dd></div></dl>
   <form action={placeOrder}><input type="hidden" name="school" value={school?"yes":"no"}/><input type="hidden" name="quote" value={quote.quote_id}/><SubmitButton pendingLabel="Reserving stock…">{school?"Simulate payment":"Reserve and pay"} {peso(quote.amount_centavos)}</SubmitButton></form>
   </div></section>}
 </>;
}
