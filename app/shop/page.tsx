import Link from "next/link";
import Form from "next/form";
import { createAdminClient } from "@/lib/supabase/admin";

const currency = new Intl.NumberFormat("en-PH", { style: "currency", currency: "PHP" });
type Offer = { title: string; label: string; price?: number };

export default async function PublicOffers({ searchParams }: { searchParams: Promise<{ q?: string; page?: string }> }) {
 const { q, page } = await searchParams;
 const query = typeof q === "string" ? q.trim().slice(0, 100) : "";
 const current = typeof page === "string" && /^\d{1,6}$/.test(page) ? Math.max(1, Math.min(100000, Number(page))) : 1;
 const result = await createAdminClient()?.rpc("department_public_offers", { p_query: query, p_page: current });
 const offers: Offer[] | null = !result?.error && Array.isArray(result?.data) ? result.data : null;
 const href = (n: number) => "/shop?" + new URLSearchParams({ q: query, page: String(n) });
 return <main className="sr-shell sp-panel" data-dept="merch">
  <header className="sr-top"><h1>Merchandise shop</h1><Link className="sr-link" href="/login">Sign in to order</Link></header>
  <section className="sr-card" aria-label="Published offers">
   <Form action="/shop" className="sr-filter">
    <label>Search<input name="q" type="search" defaultValue={query} maxLength={100}/></label>
    <button type="submit">Search</button>
    {query && <Link href="/shop">Clear search</Link>}
   </Form>
   {!offers ? <p role="status">The catalog is unavailable.</p> : offers.length === 0 ? <p role="status">{query ? "No results for this search." : "There are no products in stock yet."}</p> :
    <ul className="sr-list">{offers.slice(0, 24).map((offer, index) => <li className="sr-list-item" key={index}>
     <div><strong>{offer.title}</strong><small>{offer.label}</small></div>
     {offer.price !== undefined && <strong>{currency.format(offer.price / 100)}</strong>}
    </li>)}</ul>}
   {offers && (current > 1 || offers.length > 24) && <nav className="sr-pages" aria-label="Catalog pages">
    {current > 1 && <Link href={href(current - 1)}>Previous</Link>}
    {current < 100000 && offers.length > 24 && <Link href={href(current + 1)}>Next</Link>}
   </nav>}
  </section>
 </main>;
}
