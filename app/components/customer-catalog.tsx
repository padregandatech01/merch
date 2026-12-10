import {payMongoCheckoutReady} from "@/lib/payments/paymongo";
import SubmitButton from "@/app/components/feedback/submit-button";
import { createClient } from "@/lib/supabase/server";
import CustomerBag from "./customer-bag";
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
  const [cart,response,previews] = await Promise.all([buyer.rpc("merch_buyer_cart"),
    bagView ? null : client?.rpc("department_customer_catalog", { p_actor: id, p_query: search, p_page: current }),
    bagView || current !== 1 ? null : buyer.rpc("school_customer_samples",{p_query:search})]);
  const samples: {id:string;title:string;summary:string;content:{category?:string;source_title?:string;variant?:string;specifications?:Record<string,string>}}[] = !previews?.error && Array.isArray(previews?.data) ? previews.data : [];
  const data: Result | null = response?.error || !Array.isArray(response?.data?.items) ? null : response.data;
  const items = data?.items.slice(0,24) ?? [];
  const canAdvance = (data?.items.length ?? 0) > 24;
  const pageHref = (pageNumber: number) => "/portal?" + new URLSearchParams({ q: search, page: String(pageNumber) });
  const catalogHref = pageHref(current);

  return <main className="sr-shell sp-panel retail-shop" data-dept={departmentId}>
    <header className="sr-top">
      <div><p className="sr-kicker">{departmentName}</p><h1>{bagView ? "Your bag" : "Shop"}</h1></div>
      <details className="buyer-account"><summary>Account</summary><div><strong>{displayName}</strong>
        <form action={signOut}><SubmitButton className="sp-signout" pendingLabel="Signing out…">Sign out</SubmitButton></form>
      </div></details>
    </header>
    <nav aria-label="Buyer navigation" className="sp-nav">
      <Link href={catalogHref} aria-current={!bagView ? "page" : undefined}>Shop</Link>
      <Link href={"/portal/bag?"+new URLSearchParams({q:search,page:String(current)})} aria-current={bagView ? "page" : undefined}>Bag</Link>
      <Link href="/portal/orders">Orders</Link>
    <Link href="/portal/supplier">Supplier workspace</Link>
    </nav>
    <section className="sr-card" aria-label={bagView ? "Bag contents" : "Products"}>
      {!bagView && <><h2 id="browse">{catalogConfig.label}</h2>
      <Form action="/portal" className="sr-filter">
        <label>Search products<input type="search" name="q" defaultValue={search} maxLength={100} /></label>
        <button type="submit">Search</button>
        {search ? <Link className="sr-link" href="/portal">Clear search</Link> : null}
      </Form>
      {!data ? <p className="sr-alert" role="status">{catalogConfig.error}</p>
        : !items.length ? <p role="status">{current > 1 ? "There are no more results." : search ? "No matching results." : catalogConfig.empty}</p> : null}</>}
      <CustomerBag bagView={bagView} items={items} cart={cart.error ? null : cart.data} user={id} />
      {bagView && cart.data?.lines?.length > 0 && (payMongoCheckoutReady() ? <Link className="sr-link" href="/portal/checkout">Continue to checkout</Link> : <p className="sr-note">Online checkout is currently unavailable.</p>)}
      {data && (current > 1 || canAdvance) ? <nav className="sr-pages" aria-label="Catalog pages">
        {current > 1 ? <Link href={pageHref(current - 1)}>Previous</Link> : null}
        <span>Page {current}</span>
        {canAdvance ? <Link href={pageHref(current + 1)}>Next</Link> : null}
      </nav> : null}
    </section>
    {!bagView && samples.length>0 && <section className="mt-6 rounded-xl border border-[#c8cec5] bg-[#fffef8] p-4 sm:p-6" aria-label="Classroom merchandise concepts">
      <h2 className="text-xl font-semibold">Merchandise concepts</h2><p className="mt-2 text-sm text-[#465c5e]">Classroom supplier proposals for review. These are not stocked products and cannot be purchased.</p>
      <ul className="mt-4 grid grid-cols-[repeat(auto-fill,minmax(min(100%,235px),1fr))] gap-4">
        {samples.map(sample=><li key={sample.id} className="min-w-0 rounded-lg border border-[#c8cec5] bg-white p-4"><p className="text-xs font-semibold text-[#465c5e]">{sample.content?.source_title??"Classroom concept"}</p><h3 className="mt-2 break-words font-semibold">{sample.title}</h3><p className="mt-2 text-sm text-[#465c5e]">{sample.summary}</p>{sample.content?.variant&&<p className="mt-2 text-sm">{sample.content.variant}</p>}{sample.content?.specifications&&<details className="mt-3"><summary className="cursor-pointer font-semibold text-[#205852]">Specifications</summary><dl className="mt-2 space-y-2 text-sm">{Object.entries(sample.content.specifications).map(([k,v])=><div key={k}><dt className="capitalize text-[#465c5e]">{k.replace(/_/g," ")}</dt><dd className="break-words font-medium">{String(v)}</dd></div>)}</dl></details>}<p className="mt-4 border-t border-[#c8cec5] pt-3 text-xs font-semibold text-[#465c5e]">Concept only · Not for sale</p></li>)}
      </ul>
    </section>}
  </main>;
}
