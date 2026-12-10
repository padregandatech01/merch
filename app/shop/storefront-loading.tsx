export default function StorefrontLoading({buyer=false}:{buyer?:boolean}){
 return <main aria-busy="true" aria-label="Loading shop" className="min-h-[100svh] bg-[#f5f3eb]">
 <header className="border-b border-[#c8cec5] bg-[#fffef8]"><div className="mx-auto flex max-w-[1480px] items-center justify-between px-3 py-3 sm:px-6 lg:px-8"><div className="flex items-center gap-2"><div className="h-9 w-9 rounded-lg bg-[#dce1d6]"/><div className="space-y-1"><div className="h-4 w-20 rounded bg-[#dce1d6]"/><div className="h-3 w-24 rounded bg-[#dce1d6]"/></div></div><div className={"h-11 rounded-lg bg-[#dce1d6] "+(buyer?"w-40":"w-24")}/></div></header>
 <div className="mx-auto max-w-[1480px] animate-pulse px-3 pb-12 pt-5 sm:px-6 lg:px-8">
 <div className="h-8 w-20 rounded bg-[#dce1d6]"/><div className="mt-4 flex gap-2"><div className="h-11 flex-1 rounded-lg bg-white"/><div className="h-11 w-24 rounded-lg bg-white"/></div>
 <div className="mt-3 flex gap-2 overflow-hidden pb-2">{Array.from({length:8},(_,i)=><div key={i} className={"h-10 shrink-0 rounded-full bg-[#dce1d6] "+(i%2?"w-28":"w-20")}/>)}</div>
 <div className="mb-3 mt-3 flex items-center justify-between"><div className="h-4 w-24 rounded bg-[#dce1d6]"/><div className="h-10 w-36 rounded bg-white"/></div>
 <div className="grid grid-cols-2 gap-2 sm:grid-cols-3 sm:gap-4 lg:grid-cols-4 xl:grid-cols-5">{Array.from({length:10},(_,i)=><div key={i} className="overflow-hidden rounded-xl border border-[#c8cec5] bg-[#fffef8]"><div className="aspect-square bg-[#e8ece1]"/><div className="space-y-2 p-2.5 sm:p-3"><div className="h-3 w-20 rounded bg-[#dce1d6]"/><div className="h-9 rounded bg-[#dce1d6]"/><div className="h-6 w-24 rounded bg-[#dce1d6]"/><div className="h-3 w-20 rounded bg-[#dce1d6]"/>{buyer&&<div className="h-11 rounded-lg bg-[#dce1d6]"/>}</div></div>)}</div>
 </div></main>;
}
