"use client";
import Link from "next/link";
import {useRouter} from "next/navigation";
import {useEffect,useRef,useState,useTransition} from "react";
import {ArrowLeft,ArrowRight,Package,Search,SlidersHorizontal,ShoppingBag,UserRound,X} from "lucide-react";
import ProductVisual from "@/app/components/product-visual";
import {changeCart} from "@/app/actions/cart";
import {signOut} from "@/app/actions/auth";
import type {Catalog,Filters,Offer} from "@/lib/portal/storefront-query";

type Buyer={name:string;cart:{revision:number;lines:{id:string;quantity:number}[]}|null};
const empty:Filters={q:"",category:"",sort:"name",page:1,min:"",max:"",specKey:"",specValue:""};
const money=new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"});
const short:Record<string,string>={"Figures and collectibles":"Figures","Plushies and toys":"Plushies","Display merchandise":"Display","Drinkware and kitchenware":"Drinkware","Tech and gaming accessories":"Tech & gaming","Home and lifestyle":"Home & living","Trading cards and games":"Cards & games"};
const focus="focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#205852]";
const field="min-h-11 w-full min-w-0 rounded-lg border border-[#a8b6ad] bg-white px-3 text-sm text-[#182e30] "+focus;
const button="inline-flex min-h-11 items-center justify-center gap-2 rounded-lg bg-[#205852] px-3 py-2 text-sm font-semibold text-white hover:bg-[#17443f] disabled:opacity-50 "+focus;
export default function Storefront({filters:initialFilters,catalog:initialCatalog,buyer}:{filters:Filters;catalog:Catalog|null;buyer?:Buyer}){
 const router=useRouter(),base=buyer?"/portal":"/shop";
 const [filters,setFilters]=useState(initialFilters),[catalog,setCatalog]=useState(initialCatalog);
 const [draft,setDraft]=useState(initialFilters),latest=useRef(initialFilters),timer=useRef<ReturnType<typeof setTimeout>|null>(null);
 const request=useRef<AbortController|null>(null),generation=useRef(0);
 const [loading,setLoading]=useState(false),[loadError,setLoadError]=useState(false);
 const [scheduled,setScheduled]=useState(false),[cartPending,startCart]=useTransition(),[message,setMessage]=useState("");
 const busy=scheduled||loading;
 function href(next:Filters){const p=new URLSearchParams();for(const [k,v] of Object.entries(next)){if(k==="page"?v!==1:k==="sort"?v!=="name":Boolean(v))p.set(k,String(v));}return base+(p.size?"?"+p.toString():"");}
 function navigate(next:Filters,delay=0){
  if(timer.current)clearTimeout(timer.current);
  request.current?.abort();
  const seq=++generation.current;
  latest.current=next;setDraft(next);setScheduled(delay>0);setLoading(true);setLoadError(false);
  const go=async()=>{
   timer.current=null;setScheduled(false);
   const controller=new AbortController();request.current=controller;
   const url=href(next);
   try{
    const params=new URLSearchParams(url.split("?")[1]??"");
    if(buyer)params.set("buyer","1");
    const response=await fetch("/api/storefront?"+params.toString(),{cache:"no-store",signal:controller.signal});
    if(!response.ok)throw new Error("Catalog request failed");
    const payload=await response.json();
    if(!payload.catalog||!Array.isArray(payload.catalog.items)||typeof payload.catalog.total!=="number")throw new Error("Invalid catalog");
    if(seq!==generation.current)return;
    setCatalog(payload.catalog);setFilters(payload.filters);
    window.history.replaceState(null,"",url);
   }catch(error){if(seq===generation.current&&!controller.signal.aborted)setLoadError(true);}
   finally{if(seq===generation.current)setLoading(false);}
  };
  if(delay)timer.current=setTimeout(go,delay);else void go();
 }
 useEffect(()=>{
  const restore=()=>{
   const p=new URLSearchParams(window.location.search);
   const next={...empty,...Object.fromEntries(Object.keys(empty).filter(k=>k!=="page"&&p.has(k)).map(k=>[k,p.get(k)])),page:Math.max(1,Number(p.get("page"))||1)};
   navigate(next);
  };
  window.addEventListener("popstate",restore);
  return()=>{window.removeEventListener("popstate",restore);if(timer.current)clearTimeout(timer.current);request.current?.abort();generation.current++;};
 // The mounted shop role is fixed; the function reads the latest requested filters.
 // eslint-disable-next-line react-hooks/exhaustive-deps
 },[]);
 const change=(patch:Partial<Filters>,delay=0)=>navigate({...latest.current,...patch,page:1},delay);
 const reset=()=>navigate(empty);
 const pages=Math.max(1,Math.ceil((catalog?.total??0)/24));
 const active=Boolean(draft.q||draft.category||draft.min||draft.max||draft.specValue||draft.sort!=="name");
 const facet=catalog?.facets.find(x=>x.key===draft.specKey);
 const categories=catalog?.categories??[];
 const allDemo=Boolean(catalog?.items.length&&catalog.items.every(item=>item.demo));
 const allIllustrated=Boolean(catalog?.items.length&&catalog.items.every(item=>item.mediaKind==="demo_illustration"));
 const gridRef=useRef<HTMLElement>(null);
 function pageTo(page:number){navigate({...latest.current,page});gridRef.current?.scrollIntoView({block:"start",behavior:"instant"});}
 const pageNumbers=Array.from({length:Math.min(5,pages)},(_,i)=>Math.max(1,Math.min(filters.page-2,pages-4))+i);
 function add(item:Offer){if(!buyer?.cart||item.price===null)return;const qty=buyer.cart.lines.find(l=>l.id===item.id)?.quantity??0;startCart(async()=>{setMessage(await changeCart(item.id,qty+1,item.price!,buyer.cart!.revision));navigate(latest.current);router.refresh();});}
 return <main className="min-h-[100svh] bg-[#f5f3eb] text-[#182e30]">
 <header className="border-b border-[#c8cec5] bg-[#fffef8]"><div className="mx-auto flex max-w-[1480px] flex-wrap items-center justify-between gap-2 px-3 py-3 sm:px-6 lg:px-8">
 <Link href={base} onClick={e=>{e.preventDefault();reset();}} className={"inline-flex items-center gap-2 font-bold "+focus}><span className="grid h-9 w-9 place-items-center rounded-lg bg-[#182e30] text-[#dfef8b]"><Package size={21}/></span><span className="leading-tight"><span className="block text-base">Loxada</span><span className="block text-xs font-medium text-[#465c5e]">Merchandise</span></span></Link>
 {buyer?<nav aria-label="Buyer navigation" className="flex flex-wrap items-center gap-2 text-sm"><Link href="/portal/orders" className="p-2 font-semibold">Orders</Link><Link href="/portal/bag" className={button}><ShoppingBag size={17}/>Bag{buyer.cart?.lines.length? " ("+buyer.cart.lines.length+")":""}</Link><details className="relative"><summary className="cursor-pointer p-2 font-semibold">Account</summary><div className="absolute right-0 z-20 mt-1 w-48 rounded-lg border bg-white p-3 shadow"><p className="break-words">{buyer.name}</p><Link href="/portal/supplier" className="mt-3 block underline">Supplier workspace</Link><form action={signOut}><button className="mt-3 underline">Sign out</button></form></div></details></nav>:<div className="flex items-center gap-2"><Link href="/register" className="p-2 text-xs font-semibold sm:text-sm">Create account</Link><Link href="/login" className={button}><UserRound size={16}/>Sign in</Link></div>}
 </div></header>
 <div className="mx-auto max-w-[1480px] px-3 pb-12 pt-5 sm:px-6 lg:px-8">
 <h1 className="sr-only">Merchandise shop</h1>
 <form role="search" onSubmit={e=>{e.preventDefault();navigate({...latest.current,page:1});}} className="">
 <div className="flex items-center gap-2"><div className="relative min-w-0 flex-1"><Search size={19} className="pointer-events-none absolute left-3 top-3 text-[#465c5e]"/><input aria-label="Search merchandise" className={field+" pl-10 pr-10"} type="search" placeholder="Search merchandise" value={draft.q} maxLength={100} onChange={e=>change({q:e.target.value},300)}/>{draft.q&&<button type="button" aria-label="Clear search" onClick={()=>change({q:""})} className="absolute right-1 top-1 grid h-9 w-9 place-items-center bg-white"><X size={17}/></button>}</div>
 <details className="relative"><summary className={"flex min-h-11 cursor-pointer list-none items-center gap-2 rounded-lg border border-[#a8b6ad] bg-white px-3 text-sm font-semibold "+focus}><SlidersHorizontal size={17}/>Filters{draft.min||draft.max||draft.specValue?" •":""}</summary><div className="absolute right-0 z-10 mt-2 w-[min(320px,calc(100vw-24px))] space-y-3 rounded-xl border border-[#c8cec5] bg-[#fffef8] p-4 shadow-lg">
 <div className="grid grid-cols-2 gap-2"><label className="text-xs font-semibold">Min price (₱)<input type="number" min="0" max="1000000" step=".01" className={field+" mt-1"} value={draft.min} onChange={e=>change({min:e.target.value},400)} placeholder="0"/></label><label className="text-xs font-semibold">Max price (₱)<input type="number" min="0" max="1000000" step=".01" className={field+" mt-1"} value={draft.max} onChange={e=>change({max:e.target.value},400)} placeholder="Any"/></label></div>
 {!!catalog?.facets.length&&<><label className="block text-xs font-semibold">Specification<select className={field+" mt-1"} value={draft.specKey} onChange={e=>change({specKey:e.target.value,specValue:""})}><option value="">Any</option>{catalog.facets.map(f=><option key={f.key} value={f.key}>{f.label}</option>)}</select></label>{facet&&<label className="block text-xs font-semibold">{facet.label}<select className={field+" mt-1"} value={draft.specValue} onChange={e=>change({specValue:e.target.value})}><option value="">All</option>{facet.values.map(v=><option key={v}>{v}</option>)}</select></label>}</>}
 </div></details></div>
 <nav aria-label="Product categories" className="mt-3 flex max-w-full flex-wrap gap-1.5">{["",...categories,...(draft.category&&!categories.includes(draft.category)?[draft.category]:[])].map(c=><button type="button" key={c} aria-pressed={draft.category===c} onClick={()=>change({category:c,specKey:"",specValue:""})} className={"min-h-9 rounded-md border px-2.5 text-xs font-semibold sm:text-sm "+(draft.category===c?"border-[#205852] bg-[#205852] text-white":"border-[#c8cec5] bg-[#fffef8] text-[#205852] hover:border-[#205852]")+" "+focus}>{c?(short[c]??c):"All"}</button>)}</nav>
 </form>
 <section ref={gridRef} className="mt-4 scroll-mt-4" aria-label="Products" aria-busy={busy}><div className="mb-3 flex flex-wrap items-center justify-between gap-2"><p className="text-sm text-[#465c5e]" role="status">{busy?"Updating…":loadError?"Update failed":catalog?catalog.total+" "+(catalog.total===1?"product":"products"):"Catalog unavailable"}</p><div className="flex items-center gap-2">{active&&<button type="button" onClick={reset} className="text-sm font-semibold underline">Reset</button>}{((catalog?.total??0)>1||draft.sort!=="name")&&<label className="flex items-center gap-2 text-xs font-medium"><select aria-label="Sort" value={draft.sort} onChange={e=>change({sort:e.target.value})} className="min-h-10 max-w-[145px] rounded-lg border border-[#a8b6ad] bg-white px-2 text-sm"><option value="name">Name: A–Z</option><option value="name-desc">Name: Z–A</option><option value="price-low">Price: low to high</option><option value="price-high">Price: high to low</option><option value="newest">Newest arrivals</option></select></label>}</div></div>
 {(allDemo||allIllustrated)&&<p className="mb-3 text-xs text-[#465c5e]">{allDemo?"Classroom demo catalog. No real goods or payments.":""}{allDemo&&allIllustrated?" ":""}{allIllustrated?"Product visuals are illustrations.":""}</p>}
 {message&&<p role="status" className="mb-3 rounded-lg border bg-white p-3 text-sm">{message}</p>}
 {loadError&&<div role="alert" className="mb-3 flex flex-wrap items-center justify-between gap-2 rounded-lg border border-[#c8cec5] bg-white p-3 text-sm"><span>Could not update results. Previous results are unchanged.</span><button type="button" className={button} onClick={()=>navigate(latest.current)}>Retry</button></div>}
 {!catalog?<div className="rounded-xl border bg-white p-6"><h2 className="font-semibold">Catalog could not load.</h2><button className={button+" mt-3"} onClick={()=>navigate(latest.current)}>Try again</button></div>:catalog.items.length===0?<div className="rounded-xl border bg-white p-10 text-center"><Search size={30} className="mx-auto mb-2"/><h2 className="font-semibold">No matching products</h2><button className={button+" mt-4"} onClick={reset}>Clear filters</button></div>:
 <ul className={"grid grid-cols-[repeat(auto-fill,minmax(min(100%,220px),1fr))] gap-3 sm:gap-4 "+(busy?"opacity-65":"")}>{catalog.items.map(item=>{const fullTitle=item.title.replace(/\s*\[SCHOOL DEMO\]\s*$/i,"");const prefix=item.franchise?item.franchise+" · ":"";const title=prefix&&fullTitle.startsWith(prefix)?fullTitle.slice(prefix.length):fullTitle;const qty=buyer?.cart?.lines.find(l=>l.id===item.id)?.quantity??0;const meta=!draft.category?(short[item.label]??item.label):"";return <li key={item.id} className="relative aspect-square min-w-0 overflow-hidden rounded-xl border border-[#c8cec5] bg-[#fffef8]">
 <Link href={"/shop/"+item.id+(buyer?"?from=buyer":"")} aria-label={fullTitle} className={"absolute inset-0 flex flex-col "+focus}><ProductVisual id={item.id} title={fullTitle} category={item.label} kind={item.mediaKind} showIllustration={!allIllustrated} className="min-h-0 flex-1"/>
 <div className={"flex shrink-0 flex-col justify-between gap-0.5 p-2.5 "+(buyer?"h-[106px]":"h-[92px]")}>{(meta||(!allDemo&&item.demo))&&<p className="truncate text-[10px] leading-tight text-[#465c5e]">{meta}{!allDemo&&item.demo?(meta?" · Demo":"Demo"):""}</p>}<h2 className="line-clamp-2 break-words text-sm font-semibold leading-tight">{title}</h2><p className={"truncate text-base font-bold leading-tight tabular-nums "+(buyer?"pr-14":"")}>{item.price===null?"Price unavailable":money.format(item.price/100)}</p></div></Link>
 {buyer&&<button type="button" title="Add to bag" aria-label={"Add "+fullTitle+" to bag"} onClick={()=>add(item)} disabled={!buyer.cart||cartPending||qty>=(item.available??0)||item.price===null} className={button+" absolute bottom-2 right-2 !min-h-9 !px-2 !py-1"}>Add</button>}</li>})}</ul>}
 {catalog&&pages>1&&<nav aria-label="Catalog pages" className="mt-6 flex flex-wrap items-center justify-center gap-1.5">{filters.page>1&&<button type="button" aria-label="Previous page" disabled={busy} onClick={()=>pageTo(filters.page-1)} className={"grid h-10 w-10 place-items-center rounded-md border border-[#c8cec5] bg-white "+focus}><ArrowLeft size={17}/></button>}{pageNumbers.map(p=><button key={p} type="button" aria-label={"Page "+p} aria-current={p===filters.page?"page":undefined} disabled={busy||p===filters.page} onClick={()=>pageTo(p)} className={"grid h-10 min-w-10 place-items-center rounded-md border px-2 text-sm font-semibold "+(p===filters.page?"border-[#205852] bg-[#205852] text-white":"border-[#c8cec5] bg-white")+" "+focus}>{p}</button>)}{filters.page<pages&&<button type="button" aria-label="Next page" disabled={busy} onClick={()=>pageTo(filters.page+1)} className={"grid h-10 w-10 place-items-center rounded-md border border-[#c8cec5] bg-white "+focus}><ArrowRight size={17}/></button>}</nav>}

 </section></div></main>;
}
