import "server-only";
import {timingSafeEqual} from "node:crypto";
import {createAdminClient} from "@/lib/supabase/admin";

const department="merch";
const uuid=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
export const paymentIdPattern=/^py-[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
const requestIdPattern=/^pr-[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;
const liveProjects=["zbntqxyjyhnwknjfgucm","tmqtsurxfkbftnijxxot","brwxzsvecdlmnyxpvxdn","tfxsrvmawifmymdhxltw"];
const reference=(id:string)=>"loxada-test-"+department+"-"+id;
const amount=(value:unknown)=>typeof value==="number"&&Number.isFinite(value)&&value>0&&Number.isSafeInteger(Math.round(value*100))&&Math.abs(value*100-Math.round(value*100))<0.000001?Math.round(value*100):null;
function safeRedirect(value:unknown) {
 if(typeof value!=="string")return null;
 const u=URL.parse(value);
 // Accept only provider-returned HTTPS links on Xendit/GCash's own domains.
 return u?.protocol==="https:"&&!u.username&&!u.password&&!u.port&&["xendit.co","xendit.com","gcash.com","xen.to"].some(d=>u.hostname===d||u.hostname.endsWith("."+d))?u.toString():null;
}
export function xenditSandboxReady(){
 const key=process.env.XENDIT_TEST_SECRET_KEY;
 const u=URL.parse(process.env.NEXT_PUBLIC_SUPABASE_URL??"");
 const ref=process.env.XENDIT_TEST_DB_REF;
 const origin=URL.parse(process.env.APP_ORIGIN??"");
 // School deployment deliberately uses its existing project. Never accept a live Xendit key.
 const school=process.env.XENDIT_SCHOOL_DEPLOYMENT==="true"&&ref==="tfxsrvmawifmymdhxltw"&&origin?.origin==="https://merch-three-fawn.vercel.app";
 const isolated=process.env.VERCEL_ENV==="preview"&&!!ref&&!liveProjects.includes(ref);
 return (school||isolated)&&process.env.XENDIT_TEST_ENABLED==="true"&&
 !!key?.startsWith("xnd_development_")&&!!process.env.XENDIT_TEST_WEBHOOK_TOKEN&&
 !!ref&&/^[a-z0-9]{20}$/.test(ref)&&u?.origin==="https://"+ref+".supabase.co"&&
 origin?.protocol==="https:"&&origin.origin===process.env.APP_ORIGIN?.replace(/\/$/,"")&&
 !!process.env.SUPABASE_SECRET_KEY;
}
export function xenditCheckoutReady(){return process.env.V2_CHECKOUT_ENABLED==="true"&&xenditSandboxReady();}
export function tokenMatches(input:string){
 const token=process.env.XENDIT_TEST_WEBHOOK_TOKEN;
 if(!token||!input)return false;const a=Buffer.from(token),b=Buffer.from(input);
 return a.length===b.length&&timingSafeEqual(a,b);
}
async function api(path:string,body?:object){
 const response=await fetch("https://api.xendit.co"+path,{method:body?"POST":"GET",
 headers:{Authorization:"Basic "+Buffer.from(process.env.XENDIT_TEST_SECRET_KEY!+":").toString("base64"),
 "Content-Type":"application/json","api-version":"2024-11-11"},body:body?JSON.stringify(body):undefined,
 cache:"no-store",redirect:"error",signal:AbortSignal.timeout(12000)});
 if(!response.ok)throw Error("Xendit request requires reconciliation");
 return response.json();
}
export async function startXenditCheckout({orderId,amountCentavos,label,returnPath}:{orderId:string;amountCentavos:number;label:string;returnPath:string}){
 if(!xenditCheckoutReady()||!uuid.test(orderId)||!Number.isSafeInteger(amountCentavos)||amountCentavos<100||amountCentavos>10000000||!label.trim()||!/^\/(?!\/)[A-Za-z0-9/_-]+$/.test(returnPath))throw Error("Test checkout unavailable");
 const db=createAdminClient();if(!db)throw Error("Test checkout unavailable");
 const claim=await db.rpc("xendit_claim_checkout",{p_order:orderId,p_amount:amountCentavos});
 if(claim.error||!claim.data)throw Error("Checkout claim unavailable");
 const existing=safeRedirect(claim.data.checkout_url);if(existing)return {checkoutUrl:existing};
 if(claim.data.new!==true)throw Error("Payment request needs reconciliation");
 const returnUrl=new URL(returnPath,process.env.APP_ORIGIN!).toString();
 const p=await api("/v3/payment_requests",{reference_id:reference(orderId),type:"PAY",country:"PH",currency:"PHP",
 request_amount:amountCentavos/100,capture_method:"AUTOMATIC",channel_code:"GCASH",
 channel_properties:{success_return_url:returnUrl,failure_return_url:returnUrl},description:"LOXADA TEST "+department});
 const url=safeRedirect(Array.isArray(p.actions)?p.actions.find((a:{type?:string;descriptor?:string})=>a.type==="REDIRECT_CUSTOMER"&&a.descriptor==="WEB_URL")?.value:null);
 if(!requestIdPattern.test(p.payment_request_id)||p.reference_id!==reference(orderId)||p.currency!=="PHP"||p.country!=="PH"||p.channel_code!=="GCASH"||amount(p.request_amount)!==amountCentavos||p.status!=="REQUIRES_ACTION"||!url)throw Error("Payment request needs reconciliation");
 const bound=await db.rpc("xendit_bind_checkout",{p_order:orderId,p_request:p.payment_request_id,p_url:url});
 if(bound.error||bound.data!==true)throw Error("Payment request needs reconciliation");
 return {checkoutUrl:url};
}
export async function verifyXenditCapture(paymentId:string,ref:string){
 if(!xenditSandboxReady()||!paymentIdPattern.test(paymentId)||typeof ref!=="string"||!ref.startsWith("loxada-test-"+department+"-"))throw Error("Invalid test payment");
 const orderId=ref.slice(("loxada-test-"+department+"-").length);
 if(!uuid.test(orderId))throw Error("Invalid purchase reference");
 const p=await api("/v3/payments/"+paymentId);
 if(p.payment_id!==paymentId||p.reference_id!==ref||!requestIdPattern.test(p.payment_request_id)||p.status!=="SUCCEEDED"||p.type!=="PAY"||p.country!=="PH"||p.currency!=="PHP"||p.channel_code!=="GCASH"||p.capture_method!=="AUTOMATIC"||!Array.isArray(p.captures)||p.captures.length!==1)throw Error("Unverified payment");
 const c=p.captures[0],centavos=amount(c.capture_amount);
 if(centavos===null||centavos!==amount(p.request_amount)||typeof c.capture_id!=="string"||!/^(?:cap|cptr)-[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(c.capture_id)||typeof c.capture_timestamp!=="string"||!Number.isFinite(Date.parse(c.capture_timestamp))||Date.parse(c.capture_timestamp)>Date.now()+10000)throw Error("Capture evidence mismatch");
 const db=createAdminClient();if(!db)throw Error("Test database unavailable");
 const matched=await db.rpc("xendit_matches_checkout",{p_order:orderId,p_request:p.payment_request_id,p_amount:centavos});
 if(matched.error||matched.data!==true)throw Error("Unmatched test checkout");
 return {db,orderId,paymentId,centavos,paidAt:new Date(c.capture_timestamp).toISOString(),evidence:c.capture_id};
}

// Recover only a bound checkout owned by the current customer. No create/cancel or refund call.
export async function recoverXenditOrderPayment(actor:string,purchase:string):Promise<"updated"|"pending"|"ended"|"unavailable">{
 if(!xenditSandboxReady()||!uuid.test(actor)||!uuid.test(purchase))return "unavailable";
 const db=createAdminClient();if(!db)return "unavailable";
 try{
  const snapshot=await db.rpc("merch_xendit_recovery_snapshot",{p_actor:actor,p_order:purchase});
  if(snapshot.error||!snapshot.data)return "unavailable";
  const s=snapshot.data;
  if(["paid","refund_due","cancelled_refunded"].includes(s.state))return "updated";
  if(!["awaiting_payment","expired"].includes(s.state)||typeof s.request_id!=="string"||!requestIdPattern.test(s.request_id)||!Number.isSafeInteger(s.amount_centavos)||s.amount_centavos<100||s.amount_centavos>10000000)return "unavailable";
  const r=await api("/v3/payment_requests/"+s.request_id);
  if(r.payment_request_id!==s.request_id||r.reference_id!==reference(purchase)||r.type!=="PAY"||r.country!=="PH"||r.currency!=="PHP"||r.channel_code!=="GCASH"||r.capture_method!=="AUTOMATIC"||amount(r.request_amount)!==s.amount_centavos)return "unavailable";
  if(["REQUIRES_ACTION","PENDING","ACCEPTING_PAYMENTS","AUTHORIZED"].includes(r.status))return "pending";
  // Provider request status only: do not clear claims, release stock or create another checkout.
  if(["FAILED","EXPIRED","CANCELED"].includes(r.status))return "ended";
  if(r.status!=="SUCCEEDED"||typeof r.latest_payment_id!=="string"||!paymentIdPattern.test(r.latest_payment_id))return "unavailable";
  const p=await verifyXenditCapture(r.latest_payment_id,reference(purchase));
  if(p.orderId!==purchase||p.centavos!==s.amount_centavos)return "unavailable";
  // Identical evidence and arguments to the callback, so concurrent delivery remains idempotent.
  const saved=await p.db.rpc("merch_record_payment",{p_order:p.orderId,p_provider:"xendit",p_event:p.evidence,p_payment:p.paymentId,p_amount:p.centavos,p_currency:"PHP",p_occurred:p.paidAt});
  return saved.error||!saved.data?"unavailable":"updated";
 }catch{return "unavailable";}
}
