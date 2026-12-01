import Link from "next/link";
import {redirect} from "next/navigation";
import {requirePortal} from "@/lib/auth/authorization";
import {payMongoCheckoutReady} from "@/lib/payments/paymongo";
import Checkout from "./checkout";

export default async function CheckoutPage({searchParams}:{searchParams:Promise<{issue?:string}>}) {
 const {account,db}=await requirePortal();if(account.account_type!=="buyer") redirect("/portal");
 const {issue}=await searchParams;
 const {data,error}=await db.rpc("merch_buyer_cart");
 return <main className="sr-shell sp-panel" data-dept="merch"><Link className="sr-link" href="/portal/bag">Back to bag</Link>
  <header className="sr-top"><h1>Checkout</h1></header><section className="sr-card">
  {issue==="review" && <p role="alert">Your review expired or the stock or price changed. Review your bag and request a new total.</p>}
  {!payMongoCheckoutReady() ? <p>Online checkout is unavailable.</p> : error || !data ? <p>Your bag could not be loaded.</p> :
   !data.lines?.length ? <p>Your bag is empty.</p> : <Checkout revision={data.revision}/>}</section></main>;
}
