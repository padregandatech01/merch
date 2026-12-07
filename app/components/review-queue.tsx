"use client";
import {useState} from "react";
import Link from "next/link";
import ExportCsv from "./export-csv";
import {formatReceiptDate,type ReviewRead} from "@/lib/portal/supply-model";
type Row=ReviewRead["submissions"][number]&{roleLabel:string};
export default function ReviewQueue({items}:{items:Row[]}){
 const [query,setQuery]=useState(""),[role,setRole]=useState("all"),[order,setOrder]=useState("newest");const rows=items.slice(0,25);
 const roles=[...new Map(rows.map(r=>[r.supplier_role,r.roleLabel])).entries()];
 const visible=rows.filter(r=>(role==="all"||r.supplier_role===role)&&(r.title+" "+r.display_name).toLowerCase().includes(query.trim().toLowerCase())).sort((a,b)=>(Date.parse(b.recorded_at)-Date.parse(a.recorded_at))*(order==="newest"?1:-1));
 return <><div className="sp-form"><label>Find a submission or supplier<input type="search" maxLength={100} value={query} onChange={e=>setQuery(e.target.value)}/></label><label>Supplier type<select value={role} onChange={e=>setRole(e.target.value)}><option value="all">All types</option>{roles.map(([key,label])=><option key={key} value={key}>{label}</option>)}</select></label><label>Review order<select value={order} onChange={e=>setOrder(e.target.value)}><option value="newest">Newest on this page</option><option value="oldest">Oldest on this page</option></select></label></div><p role="status">{visible.length} of {rows.length} submissions on this page</p><ExportCsv filename="loxada-review-queue.csv" label="Export filtered review list" rows={[["Title","Supplier","Supplier type","Revision","Submitted at (UTC)","Record ID"],...visible.map(r=>[r.title,r.display_name,r.roleLabel,r.revision,r.recorded_at,r.id])]}/>{visible.length?<ul className="sr-list">{visible.map(r=><li key={r.id+":"+r.revision} className="sr-list-item"><div><strong>{r.title}</strong><small>{r.display_name} · {r.roleLabel} · Version {r.revision} · {formatReceiptDate(r.recorded_at)} PHT</small></div><Link className="sr-link" href={"/admin/supply-work?"+new URLSearchParams({item:r.id,version:String(r.revision)})}>Review exact version</Link></li>)}</ul>:<p>No matches. <button type="button" onClick={()=>{setQuery("");setRole("all");setOrder("newest");}}>Clear filters</button></p>}</>;
}
