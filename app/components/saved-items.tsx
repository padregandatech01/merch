"use client";
import {useSyncExternalStore,useState} from "react";
import Link from "next/link";
type Kind="book"|"chapter"|"episode"|"product";
type Item={kind:Kind;id:string;title:string;label:string;query?:string};
const event="loxada-saved-items";
const keyFor=(account:string)=>"loxada-saved-v1:"+account;
function subscribe(fn:()=>void){window.addEventListener(event,fn);window.addEventListener("storage",fn);return()=>{window.removeEventListener(event,fn);window.removeEventListener("storage",fn);};}
function decode(raw:string):Item[]{try{const v=JSON.parse(raw);return Array.isArray(v)?v.filter((x:Item)=>x&&["book","chapter","episode","product"].includes(x.kind)&&typeof x.id==="string"&&/^[0-9a-f-]{36}$/i.test(x.id)&&typeof x.title==="string"&&x.title.length<=240&&typeof x.label==="string"&&x.label.length<=160&&(x.query===undefined||typeof x.query==="string"&&x.query.length<=100)).slice(0,40):[];}catch{return [];}}
function read(account:string){try{return localStorage.getItem(keyFor(account))??"[]";}catch{return "[]";}}
function write(account:string,items:Item[]){try{localStorage.setItem(keyFor(account),JSON.stringify(items));window.dispatchEvent(new Event(event));return true;}catch{return false;}}
const same=(a:Item,b:Item)=>a.kind===b.kind&&a.id===b.id;
function href(x:Item){return x.kind==="book"?"/portal/books/"+x.id:x.kind==="chapter"?"/portal/read/"+x.id:x.kind==="episode"?"/watch/"+x.id:"/portal?"+new URLSearchParams({q:x.query??x.title.slice(0,100)});
}
export function SaveItem({account,kind,id,title,label="",query}:{account:string;kind:Kind;id:string;title:string;label?:string;query?:string}){
 const [notice,setNotice]=useState("");const rows=decode(useSyncExternalStore(subscribe,()=>read(account),()=>"[]"));const item:Item={kind,id,title:title.slice(0,240),label:label.slice(0,160),query:query?.slice(0,100)};const selected=rows.some(x=>same(x,item));
 return <span><button type="button" aria-pressed={selected} aria-label={(selected?"Remove saved ":"Save ")+title} onClick={()=>{const latest=decode(read(account));const exists=latest.some(x=>same(x,item));if(!exists&&latest.length>=40){setNotice("Saved list is full (40 items). Remove one first.");return;}setNotice(write(account,exists?latest.filter(x=>!same(x,item)):[item,...latest])?"":"Browser storage is unavailable.");}}>{selected?"Saved ✓":"Save for later"}</button>{notice&&<small role="status">{notice}</small>}</span>;
}
export default function SavedItems({account,heading,kinds}:{account:string;heading:string;kinds:Kind[]}){
 const [notice,setNotice]=useState("");const rows=decode(useSyncExternalStore(subscribe,()=>read(account),()=>"[]")).filter(x=>kinds.includes(x.kind));
 return <details className="sr-card"><summary>{heading} ({rows.length})</summary><p className="sr-note">Saved on this browser for this account. Availability, prices and access are checked when you open an item.</p>{rows.length?<ul className="sr-list">{rows.map(x=><li key={x.kind+":"+x.id} className="sr-list-item"><div><strong><Link className="sr-link" prefetch={false} href={href(x)}>{x.title}</Link></strong><small>{x.label}{x.kind==="product"?" · Find current offer":""}</small></div><button type="button" aria-label={"Remove "+x.title} onClick={()=>setNotice(write(account,decode(read(account)).filter(v=>!same(v,x)))?"":"Could not remove saved item.")}>Remove</button></li>)}</ul>:<p>Nothing saved yet. Use Save for later on an item.</p>}{notice&&<p role="status">{notice}</p>}</details>;
}
