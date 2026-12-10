export default function StorefrontLoading({buyer=false}:{buyer?:boolean}){
 return <main aria-busy="true" aria-label="Loading shop" className="min-h-[100svh] bg-[#f5f3eb]">
 <header className="border-b border-[#c8cec5] bg-[#fffef8]"><div className="mx-auto flex max-w-[1480px] items-center justify-between px-3 py-3 sm:px-6 lg:px-8"><div className="flex items-center gap-2"><div className="h-9 w-9 rounded-lg bg-[#dce1d6]"/><div className="space-y-1"><div className="h-4 w-20 rounded bg-[#dce1d6]"/><div className="h-3 w-24 rounded bg-[#dce1d6]"/></div></div><div className={"h-11 rounded-lg bg-[#dce1d6] "+(buyer?"w-40":"w-24")}/></div></header>
 <div className="mx-auto max-w-[1480px] animate-pulse px-3 pb-12 pt-5 sm:px-6 lg:px-8">
 <div className="flex gap-2"><div className="h-11 flex-1 rounded-lg bg-white"/><div className="h-11 w-24 rounded-lg bg-white"/></div>
 <div className="mt-3 flex flex-wrap gap-1.5">{Array.from({length:13},(_,i)=><div key={i} className={"h-9 rounded-md bg-[#dce1d6] "+(i%3===0?"w-24":i%3===1?"w-20":"w-16")}/>)}</div>
 <div className="mb-3 mt-4 flex items-center justify-between"><div className="h-4 w-24 rounded bg-[#dce1d6]"/><div className="h-10 w-36 rounded bg-white"/></div>
 <div className="mb-3 h-4 w-64 max-w-full rounded bg-[#dce1d6]"/>
 <div className="grid grid-cols-[repeat(auto-fill,minmax(min(100%,220px),1fr))] gap-3 sm:gap-4">{Array.from({length:10},(_,i)=><div key={i} className="relative aspect-square min-w-0 overflow-hidden rounded-xl border border-[#c8cec5] bg-[#fffef8]"><div className="absolute inset-0 flex flex-col"><div className="min-h-0 flex-1 bg-[#e8ece1]"/><div className={"flex shrink-0 flex-col justify-between gap-0.5 p-2.5 "+(buyer?"h-[106px]":"h-[92px]")}><div className="h-3 w-24 rounded bg-[#dce1d6]"/><div className="h-8 rounded bg-[#dce1d6]"/><div className="h-5 w-20 rounded bg-[#dce1d6]"/></div></div>{buyer&&<div className="absolute bottom-2 right-2 h-9 w-12 rounded-lg bg-[#dce1d6]"/>}</div>)}</div>
 </div></main>;
}
