"use client";
import {useState} from "react";
import Link from "next/link";
import {formatReceiptDate,supplyLabel,type SupplyRead} from "@/lib/portal/supply-model";
export default function SupplyRecordList({items}:{items:SupplyRead["items"]}){
 const [query,setQuery]=useState("");const [filter,setFilter]=useState("all");const records=items.slice(0,25);
 const shown=records.filter(x=>(filter==="all"||x.state===filter)&&x.title.toLowerCase().includes(query.trim().toLowerCase()));
 return <><div className="sp-form"><label>Find work on this page<input type="search" maxLength={100} value={query} onChange={e=>setQuery(e.target.value)}/></label><label>Work status<select value={filter} onChange={e=>setFilter(e.target.value)}><option value="all">All ({records.length})</option><option value="draft">Drafts ({records.filter(x=>x.state==="draft").length})</option><option value="submitted">Submitted ({records.filter(x=>x.state==="submitted").length})</option></select></label></div><p role="status">{shown.length} of {records.length} records on this page</p>{shown.length?<ul className="sr-list">{shown.map(x=><li key={x.id} className="sr-list-item"><div><strong>{x.title}</strong><small>{supplyLabel(x.state)} · Version {x.revision} · {formatReceiptDate(x.updated_at)} PHT</small></div><Link className="sr-link" href={"/portal/supply?item="+x.id}>{x.state==="draft"?"Continue draft":"Review submission"}</Link></li>)}</ul>:<p>No matching records. <button type="button" onClick={()=>{setQuery("");setFilter("all");}}>Clear filters</button></p>}</>;
}
