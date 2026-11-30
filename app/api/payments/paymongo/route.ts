import {createAdminClient} from "@/lib/supabase/admin";
import {isPayMongoEnvironment, payMongoMode} from "@/lib/payments/paymongo";
import {checkSignature, paidCheckout} from "@/lib/payments/paymongo-evidence";

export const runtime="nodejs";

export async function POST(request: Request) {
  const mode=payMongoMode();
  const secret=process.env.PAYMONGO_WEBHOOK_SECRET;
  const db=createAdminClient();
  if (!mode||!secret||!db||!isPayMongoEnvironment(mode)) {
    return Response.json({status:"unavailable"},{status:503});
  }
  const raw=await request.text();
  if (Buffer.byteLength(raw)>131072) return Response.json({status:"too_large"},{status:413});
  if (!checkSignature(raw,request.headers.get("paymongo-signature")??"",secret,mode==="live")) {
    return Response.json({status:"invalid_signature"},{status:401});
  }
  let payload: unknown;
  try {payload=JSON.parse(raw);} catch {return Response.json({status:"invalid_event"},{status:400});}
  const paid=paidCheckout(payload,mode==="live");
  if (!paid) return Response.json({status:"unrecognized_event"},{status:422});
  const match=await db.rpc("paymongo_matches_checkout",{p_order:paid.orderId,p_session:paid.sessionId,p_live:mode==="live"});
  // An early delivery can race the checkout response; permit provider retries.
  if (match.error||match.data!==true) return Response.json({status:"unmatched_session"},{status:503});
  const result=await db.rpc("merch_record_payment",{p_order:paid.orderId,p_provider:"paymongo",p_event:paid.ref,
    p_payment:paid.chargeId,p_amount:paid.amount,p_currency:paid.currency,p_occurred:paid.paidAt});
  if (result.error) return Response.json({status:"retry"},{status:503});
  return Response.json({status:"recorded"});
}
