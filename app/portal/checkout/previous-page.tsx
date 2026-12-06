import Link from "next/link";
import {redirect} from "next/navigation";
import {requirePortal} from "@/lib/auth/authorization";
import {checkoutReady} from "@/lib/payments/checkout";
import Checkout from "./checkout";

export default async function CheckoutPage({searchParams}:{searchParams:Promise<{issue?:string}>}) {
 const {account,db,user}=await requirePortal();if(account.account_type!=="buyer") redirect("/portal");
 const {issue}=await searchParams;
 const {data,error}=await db.rpc("merch_buyer_cart");
 const school=String(user.app_metadata?.loxada_demo)==="true"&&Array.isArray(data?.lines)&&data.lines.length>0&&data.lines.every((line:{title?:string})=>line.title?.endsWith("[SCHOOL DEMO]"));
 return <main className="sr-shell sp-panel retail-checkout" data-dept="merch"><Link className="sr-link" href="/portal/bag">Back to bag</Link>
  <header className="sr-top"><h1>Checkout</h1></header><section className="sr-card">
  {issue==="review" && <p role="alert">Your review expired or the stock or price changed. Review your bag and request a new total.</p>}
  {!school&&!checkoutReady() ? <p>Online checkout is unavailable.</p> : error || !data ? <p>Your bag could not be loaded.</p> :
   !data.lines?.length ? <p>Your bag is empty.</p> : <Checkout revision={data.revision} school={school}/>}</section></main>;
}
