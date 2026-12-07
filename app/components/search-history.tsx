"use client";
import {useEffect,useSyncExternalStore} from "react";
import Link from "next/link";
const event="loxada-search-history";
function subscribe(fn:()=>void){window.addEventListener("storage",fn);window.addEventListener(event,fn);return()=>{window.removeEventListener("storage",fn);window.removeEventListener(event,fn);};}
function terms(raw:string):string[]{try{const v=JSON.parse(raw);return Array.isArray(v)?v.filter((x:unknown):x is string=>typeof x==="string"&&x.trim().length>0&&x.length<=100).slice(0,8):[];}catch{return [];}}
export default function SearchHistory({account,query}:{account:string;query:string}){
 const key="loxada-search-v1:"+account;
 const read=()=>{try{return localStorage.getItem(key)??"[]";}catch{return "[]";}};
 const recent=terms(useSyncExternalStore(subscribe,read,()=>"[]"));
 useEffect(()=>{const q=query.trim().slice(0,100);if(!q)return;try{const old=terms(localStorage.getItem(key)??"[]");localStorage.setItem(key,JSON.stringify([q,...old.filter(t=>t.toLowerCase()!==q.toLowerCase())].slice(0,8)));window.dispatchEvent(new Event(event));}catch{}},[key,query]);
 if(!recent.length)return null;
 return <section className="sr-card" aria-label="Recent searches"><p><strong>Recent searches</strong> · <small>On this browser</small></p><div className="sr-actions">{recent.map(t=><Link key={t} className="sr-link" href={"/portal?"+new URLSearchParams({q:t})}>{t}</Link>)}<button type="button" onClick={()=>{try{localStorage.removeItem(key);window.dispatchEvent(new Event(event));}catch{}}}>Clear history</button></div></section>;
}
