import "server-only";
import {createAdminClient} from "@/lib/supabase/admin";
import {checkoutUrl, orderPattern, sessionPattern} from "./paymongo-evidence";

export function payMongoMode() {
  const mode = process.env.PAYMONGO_MODE;
  return mode === "live" || mode === "test" ? mode : null;
}

export function isPayMongoEnvironment(mode: "live" | "test") {
  return mode === "live" ? process.env.VERCEL_ENV === "production" : process.env.VERCEL_ENV !== "production";
}

export function payMongoCheckoutReady() {
  const mode=payMongoMode();
  const secret=process.env.PAYMONGO_SECRET_KEY;
  const origin=URL.parse(process.env.APP_ORIGIN ?? "");
  return process.env.V2_CHECKOUT_ENABLED === "true" &&
    !!mode && isPayMongoEnvironment(mode) &&
    !!secret?.startsWith("sk_" + mode + "_") && !!process.env.PAYMONGO_WEBHOOK_SECRET &&
    origin?.protocol === "https:" && origin.origin === process.env.APP_ORIGIN?.replace(/\/$/, "") &&
    !!process.env.SUPABASE_SECRET_KEY;
}

export async function startPayMongoCheckout({orderId,amountCentavos,label,returnPath}:{
  orderId:string; amountCentavos:number; label:string; returnPath:string;
}) {
  if (!payMongoCheckoutReady() || !orderPattern.test(orderId) || !Number.isSafeInteger(amountCentavos) ||
      amountCentavos <= 0 || !label.trim() || !/^\/(?!\/)[A-Za-z0-9/_-]+$/.test(returnPath)) {
    throw new Error("Online checkout is unavailable.");
  }
  const db=createAdminClient();
  const live=payMongoMode()==="live";
  if (!db) throw new Error("Online checkout is unavailable.");
  const claimed=await db.rpc("paymongo_claim_checkout",{p_order:orderId,p_amount:amountCentavos,p_live:live});
  if (claimed.error || !claimed.data) throw new Error("Could not prepare payment.");
  const existing=checkoutUrl(claimed.data.checkout_url);
  if (existing) return {checkoutUrl:existing};
  if (claimed.data.new!==true) throw new Error("Payment is awaiting reconciliation.");

  const returnUrl=new URL(returnPath,process.env.APP_ORIGIN!).toString();
  const response=await fetch("https://api.paymongo.com/v2/checkout_sessions",{
    method:"POST",
    headers:{Authorization:"Basic "+Buffer.from(process.env.PAYMONGO_SECRET_KEY!+":").toString("base64"),"Content-Type":"application/json"},
    body:JSON.stringify({data:{attributes:{
      line_items:[{name:label.trim().slice(0,100),amount:amountCentavos,currency:"PHP",quantity:1}],
      payment_method_types:["card","gcash"],pass_on_fees:false,reference_number:orderId,success_url:returnUrl,cancel_url:returnUrl
    }}}),
    cache:"no-store",signal:AbortSignal.timeout(12000)
  });
  if (!response.ok) throw new Error("Payment could not be prepared and needs reconciliation.");
  const result=await response.json();
  const id=result.data?.id;
  const url=checkoutUrl(result.data?.attributes?.checkout_url);
  if (typeof id!=="string"||!sessionPattern.test(id)||!url||result.data?.attributes?.livemode!==live) {
    throw new Error("Could not verify checkout session.");
  }
  const bound=await db.rpc("paymongo_bind_checkout",{p_order:orderId,p_session:id,p_url:url});
  if (bound.error||bound.data!==true) throw new Error("Payment is awaiting reconciliation.");
  return {checkoutUrl:url};
}
