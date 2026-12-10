import Link from "next/link";
import {notFound} from "next/navigation";
import {createAdminClient} from "@/lib/supabase/admin";
import {ArrowLeft,ImageOff,ShoppingBag} from "lucide-react";

type Product = {id:string;title:string;category:string;price:number|null;demo:boolean;description:string|null;franchise:string|null;character:string|null;specifications:{label:string;value:string}[]};
export default async function ProductDetails({params}:{params:Promise<{productId:string}>}) {
 const {productId}=await params;
 if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(productId))notFound();
 const result=await createAdminClient()?.rpc("merch_public_product_detail",{p_id:productId});
 if(!result||result.error)return <main className="mx-auto max-w-3xl p-6"><h1 className="text-2xl font-bold">Product unavailable</h1><p className="mt-2">The product details could not be loaded.</p><Link className="mt-4 inline-block underline" href="/shop">Back to shop</Link></main>;
 if(!result.data)notFound();
 const p:Product=result.data;
 const title=p.title.replace(/\s*\[SCHOOL DEMO\]\s*$/i,"");
 return <main className="min-h-[100svh] bg-[#f5f3eb] text-[#182e30]">
  <div className="mx-auto max-w-6xl px-4 py-6 sm:px-8">
   <Link href="/shop" className="mb-6 inline-flex min-h-11 items-center gap-2 font-semibold text-[#205852] hover:underline"><ArrowLeft size={18}/>Back to shop</Link>
   <div className="grid items-start gap-6 md:grid-cols-2">
    <div className="flex aspect-square items-center justify-center rounded-xl border border-[#c8cec5] bg-[#e8ece1] text-[#465c5e]"><div className="flex flex-col items-center gap-2"><ImageOff size={36} aria-hidden="true"/><span>No approved product photo</span></div></div>
    <section className="min-w-0 rounded-xl border border-[#c8cec5] bg-[#fffef8] p-5 sm:p-7">
     <p className="text-sm text-[#465c5e]">{p.category}</p><h1 className="mt-2 break-words text-2xl font-bold tracking-tight sm:text-3xl">{title}</h1>
     {p.demo&&<p className="mt-2 text-sm font-semibold text-[#465c5e]">School demonstration item</p>}
     <p className="mt-4 text-2xl font-bold">{typeof p.price==="number"?new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"}).format(p.price/100):"Price unavailable"}</p>
     <p className="mt-2 text-sm">{p.demo?"Demo buyer eligibility required.":"Available at time of viewing."}</p>
     {p.description&&<p className="mt-5 whitespace-pre-wrap break-words">{p.description}</p>}
     <h2 className="mt-6 border-t border-[#c8cec5] pt-4 text-lg font-semibold">Product specifications</h2>
     <dl className="mt-3 divide-y divide-[#c8cec5]">
      {[...(p.franchise?[{label:"Collection",value:p.franchise}]:[]),...(p.character?[{label:"Character or subject",value:p.character}]:[]),...(p.specifications??[])].map((s)=><div key={s.label} className="grid grid-cols-[minmax(0,1fr)_minmax(0,1.5fr)] gap-3 py-2 text-sm"><dt className="text-[#465c5e]">{s.label}</dt><dd className="break-words font-medium">{s.value}</dd></div>)}
     </dl>
     {!p.franchise&&!p.character&&!p.specifications?.length&&<p className="mt-3 text-sm text-[#465c5e]">Detailed specifications have not been published.</p>}
     <Link href={"/login?"+new URLSearchParams({shop_q:p.title.slice(0,100)})} className="mt-6 flex min-h-11 items-center justify-center gap-2 rounded-lg bg-[#205852] px-4 py-3 font-semibold text-white"><ShoppingBag size={18}/>Sign in to shop</Link>
    </section>
   </div>
  </div>
 </main>;
}
