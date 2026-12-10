import { randomUUID } from "node:crypto";
import Link from "next/link";
import Form from "next/form";
import { requireAdmin } from "@/lib/auth/authorization";
import { createClient } from "@/lib/supabase/server";
import SubmitButton from "@/app/components/feedback/submit-button";
import { decideProduct, approvePhoto, approveSupplierPhoto } from "./actions";

import {displayProductName} from "@/lib/portal/product-display";

type Product = {id:string;sku:string;warehouse:string;title:string;category:string;price_centavos:number;revision:number;available:number;state:string};
const money = new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"});
const names:Record<string,string>={ready:"Ready to publish",scheduled:"Terms start later",expired:"Terms expired",live:"Live",paused:"Paused",withdrawn:"Withdrawn",superseded:"Replaced"};
export default async function Products({searchParams}:{searchParams:Promise<{q?:string;page?:string;result?:string}>}) {
 await requireAdmin();
 const params=await searchParams;
 const q=typeof params.q==="string"?params.q.trim().slice(0,160):"";
 const page=typeof params.page==="string"&&/^\d{1,6}$/.test(params.page)?Math.max(1,Math.min(100000,Number(params.page))):1;
 const href=(n:number)=>"/admin/products?"+new URLSearchParams({q,page:String(n)});
 const db=await createClient();
 const result=await db.rpc("merch_product_queue",{p_query:q,p_page:page});
 const entries:Product[]|null=!result.error&&Array.isArray(result.data)?result.data:null;
 return <main className="sr-shell" data-dept="merch">
  <Link className="sr-link" href="/admin/inventory">Back to inventory</Link>
  <header className="sr-top"><div><h1>Product releases</h1><p>Publish approved products with accepted stock. Pause or withdraw them from the shop when needed.</p></div></header>
  {params.result==="photo-saved"&&<p role="status" className="sr-alert">Approved image saved.</p>}
  {["photo-invalid","photo-failed"].includes(params.result??"")&&<p role="alert" className="sr-alert">Image could not be saved. Use an approved JPG, PNG or WebP under 4 MB and provide evidence.</p>}
  {params.result==="recorded"&&<p role="status" className="sr-alert">Product decision saved.</p>}
  {["invalid","failed"].includes(params.result??"")&&<p role="alert" className="sr-alert">The decision could not be saved. Check the current terms and stock before trying again.</p>}
  <section className="sr-card">
   <Form action="/admin/products" className="sr-filter"><label>Find a product<input name="q" type="search" maxLength={160} defaultValue={q}/></label><button>Search</button></Form>
   {entries===null?<p role="alert">Product releases could not be loaded.</p>:entries.length===0?<p>{q?"No approved terms match this search.":"No approved product terms are available."}</p>:
    <ul className="sr-list">{entries.slice(0,24).map(product=>{
      const publish=["ready","paused"].includes(product.state)&&product.available>0;
      const stop=["live","paused"].includes(product.state);
      return <li key={product.id} className="sr-card">
        <h2>{displayProductName(product.title)}</h2>
        <p>{product.sku} · {product.category} · {names[product.state]??"Unavailable"}</p>
        <p>{money.format(product.price_centavos/100)} · {product.available} available at {product.warehouse}</p>
        {(publish||stop)&&<details><summary>Record decision</summary><form className="sp-form" action={decideProduct}>
          <input type="hidden" name="terms" value={product.id}/><input type="hidden" name="key" value={randomUUID()}/>
          <input type="hidden" name="revision" value={product.revision}/>
          <label>Decision<select name="decision" defaultValue="" required><option value="" disabled>Choose an action</option>
            {publish&&<option value="publish">Publish</option>}{product.state==="live"&&<option value="pause">Pause sales</option>}
            {stop&&<option value="withdraw">Withdraw</option>}
          </select></label>
          <label>Decision reference<input name="reason" required maxLength={240}/></label>
          <SubmitButton pendingLabel="Saving…">Save decision</SubmitButton>
        </form></details>}
        <details className="mt-3"><summary>Approved product images</summary><form action={approvePhoto} className="sp-form"><input type="hidden" name="terms" value={product.id}/><label>Photo<input name="image" type="file" accept="image/jpeg,image/png,image/webp" required/></label><label>Image position (1 = main image)<input name="position" type="number" min={1} max={12} defaultValue={1} required/></label><label>Image description<input name="alt" required maxLength={240}/></label><label>Verified image and rights evidence reference<input name="evidence" required maxLength={300}/></label><SubmitButton pendingLabel="Uploading…">Approve and publish image</SubmitButton></form><form action={approveSupplierPhoto} className="sp-form mt-4 border-t pt-4"><input type="hidden" name="terms" value={product.id}/><h3>Use submitted supplier photo</h3><p className="sr-note">Only the exact approved procurement revision can supply the primary image.</p><label>Image description<input name="alt" required maxLength={240}/></label><label>Verified image and rights evidence<input name="evidence" required maxLength={300}/></label><SubmitButton pendingLabel="Approving…">Approve supplier photo</SubmitButton></form></details>
      </li>;
    })}</ul>}
   {entries&&(page>1||entries.length>24)&&<nav aria-label="Product pages" className="sr-pages">
    {page>1&&<Link href={href(page-1)}>Previous</Link>}{page<100000&&entries.length>24&&<Link href={href(page+1)}>Next</Link>}
   </nav>}
  </section>
 </main>;
}
