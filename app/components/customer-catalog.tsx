import SavedItems from "./saved-items";
import {LocalPortalChrome,PortalContentOnly} from "@/app/components/portal-chrome";
import WorkspaceSwitch from "./workspace-switch";
import CustomerActivity from "./customer-activity";
import SchoolSamples from "./school-samples";
import {checkoutReady} from "@/lib/payments/checkout";
import SubmitButton from "@/app/components/feedback/submit-button";
import { createClient } from "@/lib/supabase/server";
import CustomerBag from "./customer-bag";
import SearchHistory from "./search-history";
import CatalogRetry from "./catalog-retry";
import Form from "next/form";
import Link from "next/link";
import { signOut } from "@/app/actions/auth";
import { departmentId, departmentName } from "@/lib/portal/config";
import { catalogConfig } from "@/lib/portal/customer-config";
import { createAdminClient } from "@/lib/supabase/admin";

type Listing = { id: string; title: string; label: string; price?: number; available?: number };
type Result = { items: Listing[]; access: { state: "active" | "inactive" | "unavailable"; endsAt?: string } | null };

export default async function CustomerCatalog({ id, displayName, query, page, bagView }: {
  id: string; displayName: string; query?: string; page?: string; bagView: boolean
}) {
  const search = typeof query === "string" ? query.trim().slice(0,100) : "";
  const requested = typeof page === "string" && /^\d{1,6}$/.test(page) ? Number(page) : 1;
  const current = Math.max(1, Math.min(100000, requested));
  const client = createAdminClient();
  const buyer = await createClient();
  const [cart,response] = await Promise.all([buyer.rpc("merch_buyer_cart"),
    bagView ? null : client?.rpc("department_customer_catalog", { p_actor: id, p_query: search, p_page: current })]);
  const data: Result | null = response?.error || !Array.isArray(response?.data?.items) ? null : response.data;
  const items = data?.items.slice(0,24) ?? [];
  const canAdvance = (data?.items.length ?? 0) > 24;
  const pageHref = (pageNumber: number) => "/portal?" + new URLSearchParams({ q: search, page: String(pageNumber) });
  const catalogHref = pageHref(current);

  return <main className={"sr-shell sp-panel retail-shop"+(bagView?" retail-bag-page":"")} data-dept={departmentId}>
    <header className="sr-top">
      <div><p className="sr-kicker">{departmentName}</p><h1>{bagView ? "Your bag" : "Shop"}</h1></div>
      <LocalPortalChrome><details className="buyer-account"><summary>Account</summary><div><strong>{displayName}</strong><WorkspaceSwitch from="customer"/>
        <form action={signOut}><SubmitButton className="sp-signout" pendingLabel="Signing out…">Sign out</SubmitButton></form>
      </div></details></LocalPortalChrome>
    </header>
    <LocalPortalChrome><nav aria-label="Buyer navigation" className="sp-nav">
      <Link href={catalogHref} aria-current={!bagView ? "page" : undefined}>Shop</Link>
      <Link href={"/portal/bag?"+new URLSearchParams({q:search,page:String(current)})} aria-current={bagView ? "page" : undefined}>Bag{!cart.error&&cart.data?.lines?.length ? ` (${cart.data.lines.length})` : ""}</Link>
      <Link href="/portal/orders">Orders</Link>
    
    </nav></LocalPortalChrome>
    <PortalContentOnly>{!cart.error&&Array.isArray(cart.data?.lines)&&<p className="sr-note">{cart.data.lines.length} distinct {cart.data.lines.length===1?"item":"items"} in your bag</p>}</PortalContentOnly>
    <section className="sr-card" aria-label={bagView ? "Bag contents" : "Products"}>
      {!bagView && <><h2 id="browse">{catalogConfig.label}</h2>
      <Form action="/portal" className="sr-filter">
        <label>Search products<input type="search" name="q" defaultValue={search} maxLength={100} /></label>
        <button type="submit">Search</button>
        {search ? <Link className="sr-link" href="/portal">Clear search</Link> : null}
      </Form><SearchHistory key={id} account={id} query={search}/>
      {!data ? <div className="sr-alert" role="status"><p>{catalogConfig.error}</p><CatalogRetry/></div>
        : !items.length ? <p role="status">{current > 1 ? "There are no more results." : search ? "No matching results." : catalogConfig.empty}</p> : null}</>}
      {!bagView&&<SavedItems key={id} account={id} heading="Wishlist" kinds={["product"]}/>}<CustomerBag bagView={bagView} key={id} items={items} cart={cart.error ? null : cart.data} user={id} />
      {bagView && cart.data?.lines?.length > 0 && ((checkoutReady()||!!cart.data?.lines?.length&&cart.data.lines.every((line:{title?:string})=>line.title?.endsWith("[SCHOOL DEMO]")))? <Link className="retail-checkout-action" href="/portal/checkout">Continue to checkout</Link> : <p className="sr-note">Online checkout is currently unavailable.</p>)}
      {data && (current > 1 || canAdvance) ? <nav className="sr-pages" aria-label="Catalog pages">
        {current > 1 ? <Link href={pageHref(current - 1)}>Previous</Link> : null}
        <span>Page {current}</span>
        {canAdvance ? <Link href={pageHref(current + 1)}>Next</Link> : null}
      </nav> : null}
    </section>{!bagView&&current===1&&<SchoolSamples search={search}/>}{!bagView&&<CustomerActivity/>}
  </main>;
}
