import {tokenMatches,verifyXenditCapture,xenditSandboxReady,paymentIdPattern} from "@/lib/payments/xendit";
export const runtime="nodejs";
export async function POST(request:Request){
 if(!xenditSandboxReady())return Response.json({status:"unavailable"},{status:503});
 if(!tokenMatches(request.headers.get("x-callback-token")??""))return Response.json({status:"unauthorized"},{status:401});
 const raw=await request.text();if(Buffer.byteLength(raw)>4096)return Response.json({status:"too_large"},{status:413});
 try{
 const event=JSON.parse(raw);
 if(event.event!=="payment.capture"||typeof event.payment_id!=="string"||!paymentIdPattern.test(event.payment_id)||typeof event.reference_id!=="string")return Response.json({status:"invalid_event"},{status:422});
 const p=await verifyXenditCapture(event.payment_id,event.reference_id);
 const result=await p.db.rpc("merch_record_payment",{p_order:p.orderId,p_provider:"xendit",p_event:p.evidence,p_payment:p.paymentId,p_amount:p.centavos,p_currency:"PHP",p_occurred:p.paidAt});
 if(result.error)return Response.json({status:"retry"},{status:503});
 return Response.json({status:"recorded"});
 }catch{return Response.json({status:"retry"},{status:503});}
}
