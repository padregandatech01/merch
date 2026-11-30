"use client";
import {useState,useTransition} from "react";
import {usePathname,useRouter} from "next/navigation";
import {validRange} from "./display";


type Scope = {from:string;to:string;edition:string};
export default function Filters({initial,today,single,subject}:{initial:Scope;today:string;single?:boolean;subject?:string}) {
  const [draft,setDraft] = useState(initial);
  const serverScope=JSON.stringify(initial);
  const [previous,setPrevious]=useState(serverScope);
  if(serverScope!==previous){
    setPrevious(serverScope);
    setDraft(initial);
  }
  const route=usePathname(),router=useRouter();
  const [pending,startTransition] = useTransition();
  const change=(patch:Partial<Scope>)=>{
    const next={...draft,...patch};
    if(single) next.to=next.from;
    setDraft(next);
    if(!validRange(next.from,next.to,today)) return;
    const q=new URLSearchParams({from:next.from,to:next.to});
    if(subject) q.set("subject",subject);
    if(next.edition) q.set("edition",next.edition);
    startTransition(()=>router.push(route+"?"+q,{scroll:false}));
  };
  return <section aria-label="Report filters" className="commercial-filters">
    <label>{single?"Manila day":"From"}<input type="date" value={draft.from} max={today} required onChange={e=>change({from:e.target.value})}/></label>
    {!single && <label>Through<input type="date" value={draft.to} max={today} required onChange={e=>change({to:e.target.value})}/></label>}
    <span role="status">{!validRange(draft.from,draft.to,today)?"Choose valid Manila dates in order, up to 366 days through today.":pending?"Updating report…":""}</span>
  </section>;
}
