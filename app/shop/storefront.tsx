"use client";

import Link from "next/link";
import {useRouter} from "next/navigation";
import {useEffect,useRef,useState,useTransition} from "react";
import {ArrowLeft,ArrowRight,ImageOff,Package,Search,ShoppingBag,UserRound,X} from "lucide-react";

export type Offer = {id:string;title:string;label:string;price:number|null;demo?:boolean};
export type Catalog = {items:Offer[];categories:string[];categoryCounts?:Record<string,number>;total:number};
export type Filters = {q:string;category:string;sort:string;page:number};
const money = new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"});
function url(f:Filters) {
 const p = new URLSearchParams();
 if(f.q.trim())p.set("q",f.q.trim());
 if(f.category)p.set("category",f.category);
 if(f.sort!=="name")p.set("sort",f.sort);
 if(f.page>1)p.set("page",String(f.page));
 return "/shop"+(p.size?"?"+p.toString():"");
}
const focus = "focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#205852]";
const field = "h-12 w-full min-w-0 rounded-lg border border-[#a8b6ad] bg-white px-3 text-base text-[#182e30] "+focus;
const primary = "inline-flex min-h-11 items-center justify-center gap-2 rounded-lg bg-[#205852] px-4 py-2.5 text-sm font-semibold text-white hover:bg-[#17443f] "+focus;

export default function Storefront({filters,catalog}:{filters:Filters;catalog:Catalog|null}) {
 const router=useRouter();
 const [draft,setDraft]=useState(filters);
 const latest=useRef(filters);
 const timer=useRef<ReturnType<typeof setTimeout>|null>(null);
 const [scheduled,setScheduled]=useState(false);
 const [pending,startTransition]=useTransition();
 const busy=scheduled||pending;
 function cancel(){if(timer.current!==null){clearTimeout(timer.current);timer.current=null;}}
 function navigate(next:Filters,delay=0){
  cancel();
  latest.current=next;
  setDraft(next);
  setScheduled(delay>0);
  const commit=()=>{timer.current=null;setScheduled(false);startTransition(()=>router.replace(url(next),{scroll:false}));};
  if(delay)timer.current=setTimeout(commit,delay);else commit();
 }
 useEffect(()=>{
  const restore=()=>{
   if(timer.current!==null){clearTimeout(timer.current);timer.current=null;}
   setScheduled(false);
   const p=new URLSearchParams(window.location.search);
   const next={q:p.get("q")??"",category:p.get("category")??"",sort:p.get("sort")??"name",page:Math.max(1,Number(p.get("page"))||1)};
   latest.current=next;setDraft(next);
  };
  window.addEventListener("popstate",restore);
  return()=>{window.removeEventListener("popstate",restore);if(timer.current!==null)clearTimeout(timer.current);};
 },[]);
 const change=(patch:Partial<Filters>,delay=0)=>navigate({...latest.current,...patch,page:1},delay);
 const reset=()=>navigate({q:"",category:"",sort:"name",page:1});
 const pages=Math.max(1,Math.ceil((catalog?.total??0)/24));
 const active=Boolean(draft.q||draft.category||draft.sort!=="name");
 return <main className="min-h-[100svh] bg-[#f5f3eb] text-[#182e30]">
  <header className="border-b border-[#c8cec5] bg-[#fffef8]">
   <div className="mx-auto flex max-w-[1440px] flex-wrap items-center justify-between gap-3 px-4 py-4 sm:px-7 lg:px-10">
    <Link href="/shop" onClick={e=>{e.preventDefault();reset();}} className={"inline-flex items-center gap-2.5 font-bold tracking-tight "+focus}>
     <span className="grid h-10 w-10 place-items-center rounded-lg bg-[#182e30] text-[#dfef8b]"><Package size={23} aria-hidden="true"/></span>
     <span className="leading-tight"><span className="block text-lg">Loxada</span><span className="block text-xs font-medium tracking-normal text-[#465c5e]">Merchandise</span></span>
    </Link>
    <div className="flex items-center gap-2">
     <Link href="/register" className={"hidden min-h-11 items-center rounded-lg px-3 text-sm font-semibold text-[#205852] hover:bg-[#ecf1d9] sm:inline-flex "+focus}>Create account</Link>
     <Link href="/login" className={primary}><UserRound size={17} aria-hidden="true"/>Sign in</Link>
    </div>
   </div>
  </header>
  <div className="mx-auto max-w-[1440px] px-4 pb-12 pt-7 sm:px-7 sm:pt-10 lg:px-10">
   <div className="mb-6 flex flex-wrap items-end justify-between gap-3">
    <div><h1 className="text-3xl font-bold tracking-tight sm:text-4xl">Shop merchandise</h1><p className="mt-2 text-sm text-[#465c5e] sm:text-base">Browse available products. Sign in to place an order.</p></div>
    <Link href="/register" className={"text-sm font-semibold text-[#205852] underline underline-offset-4 sm:hidden "+focus}>Create account</Link>
   </div>
   <form className="rounded-xl border border-[#c8cec5] bg-[#fffef8] p-3 sm:p-4" onSubmit={e=>{e.preventDefault();navigate({...latest.current,page:1});}} role="search" aria-label="Filter merchandise">
    <div className="grid min-w-0 gap-3 md:grid-cols-[minmax(0,2fr)_minmax(0,1fr)_minmax(0,1fr)]">
     <div className="min-w-0"><label htmlFor="merch-search" className="mb-1.5 block text-sm font-semibold">Search products</label><div className="relative"><Search className="pointer-events-none absolute left-3 top-3.5 text-[#465c5e]" size={20} aria-hidden="true"/><input id="merch-search" name="q" type="search" placeholder="Search by product or category" maxLength={100} value={draft.q} onChange={e=>change({q:e.target.value},300)} className={field+" pl-10 pr-11"}/>{draft.q&&<button type="button" aria-label="Clear search" onClick={()=>change({q:""})} className={"absolute right-0 top-0 grid h-12 w-11 place-items-center rounded-lg bg-white text-[#465c5e] "+focus}><X size={18}/></button>}</div></div>
     <div className="min-w-0"><label htmlFor="merch-category" className="mb-1.5 block text-sm font-semibold">Category</label><select id="merch-category" name="category" className={field} value={draft.category} onChange={e=>change({category:e.target.value})}><option value="">All categories</option>{(catalog?.categories??[]).map(c=><option key={c} value={c}>{c}{catalog?.categoryCounts?.[c]!==undefined?` (${catalog.categoryCounts[c]})`:""}</option>)}{draft.category&&!(catalog?.categories??[]).includes(draft.category)&&<option value={draft.category}>{draft.category}</option>}</select></div>
     <div className="min-w-0"><label htmlFor="merch-sort" className="mb-1.5 block text-sm font-semibold">Sort by</label><select id="merch-sort" name="sort" className={field} value={draft.sort} onChange={e=>change({sort:e.target.value})}><option value="name">Name: A–Z</option><option value="price-low">Price: low to high</option><option value="price-high">Price: high to low</option></select></div>
    </div>
    {active&&<button type="button" onClick={reset} className={"mt-2 min-h-11 text-sm font-semibold text-[#205852] underline underline-offset-4 "+focus}>Reset all filters</button>}
   </form>
   <section className="mt-6" aria-label="Products" aria-busy={busy}>
    <div className="mb-3 flex flex-wrap items-center justify-between gap-2"><h2 className="text-lg font-semibold">Products</h2><p className="text-sm text-[#465c5e]" role="status" aria-live="polite">{busy?"Updating products…":catalog===null?"Catalog unavailable":catalog.total+" "+(catalog.total===1?"product":"products")}</p></div>
    {catalog===null?<div className="rounded-xl border border-[#c8cec5] bg-[#fffef8] p-6"><h3 className="font-semibold">We couldn't load the catalog.</h3><p className="mt-1 text-sm text-[#465c5e]">Your filters have been kept. Try loading again.</p><button type="button" className={primary+" mt-4"} onClick={()=>startTransition(()=>router.refresh())}>Try again</button></div>:catalog.items.length===0?<div className="rounded-xl border border-[#c8cec5] bg-[#fffef8] px-4 py-12 text-center"><Search className="mx-auto mb-3 text-[#465c5e]" size={30} aria-hidden="true"/><h3 className="text-lg font-semibold">{filters.page>1?"No more products":active?"No matching products":"No products available yet"}</h3><p className="mx-auto mt-2 max-w-sm text-sm text-[#465c5e]">{active?"Try a different search or reset your filters.":"Check back when more stock is published."}</p>{active&&<button type="button" onClick={reset} className={primary+" mt-4"}>Reset filters</button>}</div>:
     <ul className={"grid grid-cols-[repeat(auto-fill,minmax(min(100%,220px),1fr))] gap-3 sm:gap-4 "+(busy?"opacity-65":"")}>
      {catalog.items.map(offer=><li key={offer.id} className="flex min-w-0 flex-col overflow-hidden rounded-xl border border-[#c8cec5] bg-[#fffef8]">
       <div className="relative flex aspect-[4/3] items-center justify-center bg-[#e8ece1] text-[#465c5e]"><div className="flex flex-col items-center gap-2 px-3 text-center"><ImageOff size={32} strokeWidth={1.5} aria-hidden="true"/><span className="text-xs">No product photo</span></div>{offer.demo&&<span className="absolute left-3 top-3 rounded-md bg-[#fffef8] px-2 py-1 text-xs font-semibold">School demo</span>}</div>
       <div className="flex flex-1 flex-col gap-2 p-4"><p className="break-words text-xs font-medium text-[#465c5e]">{offer.label||"Merchandise"}</p><h3 className="break-words text-base font-semibold leading-snug">{offer.title.replace(/\s*\[SCHOOL DEMO\]\s*$/i,"")}</h3><p className="text-xl font-bold tabular-nums">{typeof offer.price==="number"?money.format(offer.price/100):"Price unavailable"}</p><p className="text-sm text-[#465c5e]">{offer.demo?"Classroom demonstration item":"In stock"}</p><div className="mt-auto pt-2"><Link href={"/login?"+new URLSearchParams({shop_q:offer.title.slice(0,100)})} className={primary+" w-full"}><ShoppingBag size={17} aria-hidden="true"/>Sign in to shop<span className="sr-only"> for {offer.title}</span></Link></div></div>
      </li>)}
     </ul>}
    {catalog&&(filters.page>1||pages>1)&&<nav aria-label="Catalog pages" className="mt-6 flex flex-wrap items-center justify-center gap-3"><button type="button" disabled={busy||filters.page<=1} onClick={()=>navigate({...latest.current,page:filters.page-1})} className={"inline-flex min-h-11 items-center gap-2 rounded-lg border border-[#a8b6ad] bg-white px-3 text-sm font-semibold disabled:opacity-40 "+focus}><ArrowLeft size={16}/>Previous</button><span className="text-sm tabular-nums">Page {filters.page} of {pages}</span><button type="button" disabled={busy||filters.page>=pages} onClick={()=>navigate({...latest.current,page:filters.page+1})} className={"inline-flex min-h-11 items-center gap-2 rounded-lg border border-[#a8b6ad] bg-white px-3 text-sm font-semibold disabled:opacity-40 "+focus}>Next<ArrowRight size={16}/></button></nav>}
   </section>
  </div>
 </main>;
}
