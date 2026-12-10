"use server";

import {redirect} from "next/navigation";
import {revalidatePath} from "next/cache";
import {requirePortal} from "@/lib/auth/authorization";
import {payMongoCheckoutReady,startPayMongoCheckout} from "@/lib/payments/paymongo";

export type Quote = {quote_id:string;items_centavos:number;delivery_centavos:number;amount_centavos:number;carrier:string;recipient:string;street:string;municipality:string;postal_code:string};
type Review = {quote?:Quote;message?:string};
export async function reviewDelivery(_previous: Review,form:FormData):Promise<Review> {
  const {db}=await requirePortal();
  const mode=await db.rpc("merch_checkout_mode");
  if(mode.data!=="school-demo"&&(mode.data!=="online"||!payMongoCheckoutReady()))return {message:"Checkout unavailable for the current bag."};
  const {data,error}=mode.data==="school-demo"?await db.rpc("merch_review_checkout_for_provider",{p_postal:"0000",p_recipient:"Classroom Buyer",p_street:"Simulated classroom address",p_revision:Number(form.get("revision")),p_provider:"school-demo"}):await db.rpc("merch_review_checkout",{p_postal:form.get("postal"),p_recipient:form.get("recipient"),p_street:form.get("street"),p_revision:Number(form.get("revision"))});
  if(error || !data) return {message:"We could not quote this bag and destination. Check the address and current items in your bag."};
  return {quote:data};
}
async function paymentUrl(orderId:string) {
  const {db}=await requirePortal();
  if(!payMongoCheckoutReady()) return null;
  const {data,error}=await db.rpc("merch_checkout_payment",{p_order:orderId});
  if(error || data?.order_id!==orderId || data.provider!=="paymongo" || data.currency!=="PHP") return null;
  try {return (await startPayMongoCheckout({orderId,amountCentavos:data.amount_centavos,label:"Merchandise order",returnPath:"/portal/orders"})).checkoutUrl;}
  catch {return null;}
}
export async function placeOrder(form:FormData) {
  const {db}=await requirePortal();
  if(form.get("mode")==="school-demo"){
   const {data,error}=await db.rpc("merch_school_confirm_checkout",{p_quote:form.get("quote")});
   if(error||!data?.order_id)redirect("/portal/checkout?issue=review");
   revalidatePath("/portal/bag");revalidatePath("/portal/orders");revalidatePath("/portal");
   redirect("/portal/orders?id="+encodeURIComponent(data.order_id));
  }
  if(!payMongoCheckoutReady()) redirect("/portal/checkout?issue=unavailable");
  const {data,error}=await db.rpc("merch_confirm_checkout",{p_quote:form.get("quote")});
  if(error || !data?.order_id) redirect("/portal/checkout?issue=review");
  revalidatePath("/portal/bag");revalidatePath("/portal/orders");
  const url=await paymentUrl(data.order_id);
  redirect(url ?? "/portal/orders?id="+data.order_id+"&issue=payment");
}
export async function continuePayment(form:FormData) {
  const id=String(form.get("order") ?? "");
  const url=await paymentUrl(id);
  redirect(url ?? "/portal/orders?id="+encodeURIComponent(id)+"&issue=payment");
}
export async function requestOrderHelp(form:FormData) {
  const {db}=await requirePortal();
  const {error}=await db.rpc("merch_request_remedy",{p_line:form.get("line"),p_kind:form.get("kind"),p_units:Number(form.get("quantity")),p_reason:form.get("reason")});
  revalidatePath("/portal/orders");
  redirect("/portal/orders?id="+encodeURIComponent(String(form.get("order") ?? ""))+(error ? "&issue=request" : "&notice=request"));
}

export async function saveFulfillment(form: FormData) {
 const {requireAdmin}=await import("@/lib/auth/authorization");
 await requireAdmin();
 const {createClient}=await import("@/lib/supabase/server");
 const db=await createClient();const id=String(form.get("order"));
 const {error}=await db.rpc("merch_post_work",{p_order:id,p_key:form.get("key"),p_allocation:form.get("allocation"),p_kind:form.get("kind"),
  p_units:Number(form.get("quantity")),p_at:String(form.get("occurred"))+"+08:00",p_evidence:form.get("evidence"),p_parent:form.get("parent")||null,
  p_tracking:form.get("tracking")||null});
 revalidatePath("/admin/orders");
 redirect("/admin/orders?id="+encodeURIComponent(id)+(error?"&issue=work":"&notice=saved"));
}
