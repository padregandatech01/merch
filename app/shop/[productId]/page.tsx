import Link from "next/link";
import {notFound} from "next/navigation";
import {createAdminClient} from "@/lib/supabase/admin";
import {ArrowLeft,ShoppingBag} from "lucide-react";
import ProductVisual from "@/app/components/product-visual";
import {createClient} from "@/lib/supabase/server";

type Product = {id:string;title:string;category:string;price:number|null;demo:boolean;description:string|null;franchise:string|null;character:string|null;specifications:{label:string;value:string}[]};
export default async function ProductDetails({params,searchParams}:{params:Promise<{productId:string}>;searchParams:Promise<{from?:string}>}) {
 const {productId}=await params;
 if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(productId))notFound();
 const service=createAdminClient();
 const [result,mediaResult]=await Promise.all([service?.rpc("merch_public_product_detail",{p_id:productId}),service?.rpc("merch_public_media",{p_id:productId})]);
 const media:{kind:string;alt:string;position:number}[]=!mediaResult?.error&&Array.isArray(mediaResult?.data)?mediaResult.data:[];
 const fromBuyer=(await searchParams).from==="buyer";
 const back=fromBuyer?"/portal":"/shop";
 const db=fromBuyer?await createClient():null;
 const signedIn=fromBuyer&&!!(await db?.auth.getUser())?.data?.user;
 if(!result||result.error)return <main className="mx-auto max-w-3xl p-6"><h1 className="text-2xl font-bold">Product unavailable</h1><p className="mt-2">The product details could not be loaded.</p><Link className="mt-4 inline-block underline" href={back}>Back to shop</Link></main>;
 if(!result.data)notFound();
 const p:Product=result.data;
 const fullTitle=p.title.replace(/\s*\[SCHOOL DEMO\]\s*$/i,"");
 const prefix=p.franchise?p.franchise+" · ":"";
 const title=prefix&&fullTitle.startsWith(prefix)?fullTitle.slice(prefix.length):fullTitle;
 return <main className="min-h-[100svh] bg-[#f5f3eb] text-[#182e30]">
  <div className="mx-auto max-w-6xl px-4 py-6 sm:px-8">
   <Link href={back} className="mb-6 inline-flex min-h-11 items-center gap-2 font-semibold text-[#205852] hover:underline"><ArrowLeft size={18}/>Back to shop</Link>
   <div className="grid items-start gap-6 md:grid-cols-2">
    <div className="min-w-0 space-y-3"><ProductVisual id={p.id} title={fullTitle} category={p.category} kind={media[0]?.kind} position={media[0]?.position} className="aspect-square rounded-xl border border-[#c8cec5]"/>{media.length>1&&<div className="grid grid-cols-3 gap-2">{media.slice(1).map(m=><a key={m.position} href={"/shop/"+p.id+"/media/"+m.position} target="_blank" rel="noreferrer" aria-label={m.alt}><ProductVisual id={p.id} title={m.alt} category={p.category} kind={m.kind} position={m.position} className="aspect-square rounded-lg border"/></a>)}</div>}{media[0]?.kind==="demo_illustration"&&<p className="text-xs text-[#465c5e]">Original illustrative classroom mockup; not a photo of physical stock.</p>}</div>
    <section className="min-w-0 rounded-xl border border-[#c8cec5] bg-[#fffef8] p-5 sm:p-7">
     <p className="text-sm text-[#465c5e]">{p.category}</p><h1 className="mt-2 break-words text-2xl font-bold tracking-tight sm:text-3xl">{title}</h1>
     {p.demo&&<p className="mt-2 text-sm font-semibold text-[#465c5e]">School demonstration item</p>}
     <p className="mt-4 text-2xl font-bold">{typeof p.price==="number"?new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"}).format(p.price/100):"Price unavailable"}</p>
     <p className="mt-2 text-sm">{p.demo?"Demo buyer eligibility required.":"Available at time of viewing."}</p>
     {p.description&&<p className="mt-5 whitespace-pre-wrap break-words">{p.description}</p>}
     <h2 className="mt-6 border-t border-[#c8cec5] pt-4 text-lg font-semibold">Product specifications</h2>
     <dl className="mt-3 divide-y divide-[#c8cec5]">
      {[...(p.character?[{label:"Character or subject",value:p.character}]:[]),...(p.specifications??[])].map((s)=><div key={s.label} className="grid grid-cols-[minmax(0,1fr)_minmax(0,1.5fr)] gap-3 py-2 text-sm"><dt className="text-[#465c5e]">{s.label}</dt><dd className="break-words font-medium">{s.value}</dd></div>)}
     </dl>
     {!p.character&&!p.specifications?.length&&<p className="mt-3 text-sm text-[#465c5e]">Detailed specifications have not been published.</p>}
     <Link href={signedIn?"/portal?"+new URLSearchParams({q:p.title.slice(0,100)}):"/login?"+new URLSearchParams({shop_q:p.title.slice(0,100)})} className="mt-6 flex min-h-11 items-center justify-center gap-2 rounded-lg bg-[#205852] px-4 py-3 font-semibold text-white"><ShoppingBag size={18}/>{signedIn?"Find in your shop":"Sign in to shop"}</Link>
    </section>
   </div>
  </div>
 </main>;
}
