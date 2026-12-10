import {payMongoCheckoutReady} from "@/lib/payments/paymongo";
import SubmitButton from "@/app/components/feedback/submit-button";
import {createClient} from "@/lib/supabase/server";
import CustomerBag from "./customer-bag";
import Link from "next/link";
import {signOut} from "@/app/actions/auth";
import {departmentId} from "@/lib/portal/config";

export default async function CustomerCatalog({displayName}:{displayName:string}) {
 const buyer=await createClient();
 const [cart,mode]=await Promise.all([buyer.rpc("merch_buyer_cart"),buyer.rpc("merch_checkout_mode")]);
 const saved=cart.error?null:cart.data;
 const canCheckout=mode.data==="school-demo"||(mode.data==="online"&&payMongoCheckoutReady());
 return <main className="sr-shell sp-panel retail-shop" data-dept={departmentId}>
  <header className="sr-top"><h1>Your bag</h1><details className="buyer-account"><summary>Account</summary><div><strong>{displayName}</strong><Link href="/portal/supplier">Supplier application</Link><form action={signOut}><SubmitButton className="sp-signout" pendingLabel="Signing out…">Sign out</SubmitButton></form></div></details></header>
  <nav className="sp-nav" aria-label="Buyer navigation"><Link href="/portal">Shop</Link><Link href="/portal/bag" aria-current="page">Bag</Link><Link href="/portal/orders">Orders</Link></nav>
  <section className="sr-card" aria-label="Bag contents">
   <CustomerBag cart={saved}/>
   {saved?.lines?.length>0&&(canCheckout?<Link className="sr-link" href="/portal/checkout">Continue to checkout</Link>:<p role="status" className="sr-note">Checkout is currently unavailable.</p>)}
  </section>
 </main>;
}
