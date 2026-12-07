"use client";

import Link from "next/link";
import {SaveItem} from "./saved-items";
import { changeCart } from "@/app/actions/cart";
import { useState, useTransition, useSyncExternalStore } from "react";
import {useRouter} from "next/navigation";

type Item = { id: string; title: string; label: string; price?: number; available?: number };
type Saved = { id: string; title: string; price: number; quantity: number };
const peso = new Intl.NumberFormat("en-PH", { style: "currency", currency: "PHP" });
const eventName = "loxada-bag-change";

function subscribe(callback: () => void) {
  window.addEventListener("storage", callback);
  window.addEventListener(eventName, callback);
  return () => {
    window.removeEventListener("storage", callback);
    window.removeEventListener(eventName, callback);
  };
}

function entries(raw: string): Saved[] {
  try {
    const decoded: unknown = JSON.parse(raw);
    if (!Array.isArray(decoded)) return [];
    return decoded.filter(item => item && typeof item.id === "string" && typeof item.title === "string"
      && Number.isSafeInteger(item.price) && item.price > 0 && Number.isSafeInteger(item.quantity) && item.quantity > 0);
  } catch {
    return [];
  }
}

export default function CustomerBag({ user, items, cart, bagView }: {
  bagView: boolean; user: string; items: Item[]; cart: {revision: number; lines: Saved[]} | null;
}) {
  const [pending, start] = useTransition();
  const router=useRouter();
  const [message, setMessage] = useState("");
  const [quantities,setQuantities]=useState<Record<string,number>>({});
  const [removed,setRemoved]=useState<Saved|null>(null);
  const key = "loxada-merch-bag:" + user;
  const read = () => {
    try { return localStorage.getItem(key) ?? "[]"; } catch { return "[]"; }
  };
  const previous = entries(useSyncExternalStore(subscribe, read, () => "[]"));
  const saved = cart?.lines ?? [];
  const subtotal = saved.reduce((sum,line)=>sum+BigInt(line.price)*BigInt(line.quantity),BigInt(0));
  const subtotalLabel = "₱"+(subtotal/BigInt(100)).toLocaleString("en-PH")+"."+String(subtotal%BigInt(100)).padStart(2,"0");
  function change(item: Item, quantity: number, undo?:Saved) {
    if (!cart) return;
    start(async () => {const result=await changeCart(item.id,quantity,item.price??0,cart.revision);setMessage(result);if(result==="Bag updated.")setRemoved(undo??null);router.refresh();});
  }

  return <>
    {!bagView && items.length ? <ul className="sr-list retail-products">{items.map(item => {
      const quantity = saved.find(line => line.id === item.id)?.quantity ?? 0;
      const remaining=Math.max(0,(item.available??0)-quantity);const add=Math.min(remaining,Math.max(1,quantities[item.id]??1));
      return <li className="sr-list-item" key={item.id}>
        <div><strong>{item.title}</strong><small>{item.label}</small><small>{Number.isSafeInteger(item.available)?`${item.available} available`:"Availability unavailable"}{quantity>0?` · ${quantity} in your bag`:""}</small>{Number.isSafeInteger(item.price)&&<b className="retail-price">{peso.format(item.price!/100)}</b>}</div>
        <div className="bag-line-actions"><SaveItem account={user} kind="product" id={item.id} title={item.title} label={item.label} query={item.title.replace(/\s*\[SCHOOL DEMO\]$/,"")}/>{remaining>0&&<label>Qty<input aria-label={"Quantity to add for "+item.title} type="number" min={1} max={remaining} value={add} disabled={pending} onChange={e=>setQuantities(q=>({...q,[item.id]:Math.max(1,Math.min(remaining,Math.floor(Number(e.target.value)||1)))}))}/></label>}<button disabled={!cart || pending || !Number.isSafeInteger(item.price) || add<1} onClick={() => change(item, quantity + add)}>Add {add>1?add+" ":""}to bag<span className="sr-only"> {item.title}</span></button></div>
      </li>;
    })}</ul> : null}
    {!bagView && message && <p role="status">{message} {saved.length>0&&<Link href="/portal/bag">View bag ({saved.reduce((n,l)=>n+l.quantity,0)})</Link>}</p>}
    {bagView && <div className="retail-bag">

      <p role="status">{message || (cart ? "Saved to your buyer account." : "Your bag is unavailable.")}</p>{removed&&!saved.some(line=>line.id===removed.id)&&<p>{removed.title} removed. <button type="button" disabled={!cart||pending} onClick={()=>change({...removed,label:""},removed.quantity)}>Undo remove</button> <small>Current price and stock will be checked.</small></p>}
      {saved.length ? <ul className="sr-list">{saved.map(line => <li className="sr-list-item" key={line.id}>
        <div><strong>{line.title}</strong><small>{line.quantity} × {peso.format(line.price / 100)}</small></div>
        <div className="bag-line-actions"><button disabled={pending || line.quantity===1} aria-label={"Decrease quantity of "+line.title} onClick={() => change({ ...line,label:"" },line.quantity-1)}>−</button>
        <button disabled={pending} aria-label={"Increase quantity of "+line.title} onClick={() => change({ ...line,label:"" },line.quantity+1)}>+</button>
        <button disabled={pending} onClick={() => change({ ...line, label: "" }, 0,line)}>Remove<span className="sr-only"> {line.title}</span></button></div>
      </li>)}</ul> : cart ? <p>Your bag is empty. <Link href="/portal" className="sr-link">Browse the shop</Link></p> : null}
      {saved.length > 0 && <div className="retail-subtotal"><span>Item subtotal</span><strong>{subtotalLabel}</strong></div>}
      {previous.length ? <details><summary>Previously saved in this browser</summary><ul>{previous.map(line =>
        <li key={line.id}>{line.quantity} × {line.title}</li>)}</ul><p>Open the shop to add available items at today’s price.</p></details> : null}
    </div>}
  </>;
}
