"use client";

import Link from "next/link";
import {displayProductName} from "@/lib/portal/product-display";
import { changeCart } from "@/app/actions/cart";
import { useState, useTransition, useSyncExternalStore } from "react";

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
  const [message, setMessage] = useState("");
  const key = "loxada-merch-bag:" + user;
  const read = () => {
    try { return localStorage.getItem(key) ?? "[]"; } catch { return "[]"; }
  };
  const previous = entries(useSyncExternalStore(subscribe, read, () => "[]"));
  const saved = cart?.lines ?? [];
  const subtotal = saved.reduce((sum,line)=>sum+BigInt(line.price)*BigInt(line.quantity),BigInt(0));
  const subtotalLabel = "₱"+(subtotal/BigInt(100)).toLocaleString("en-PH")+"."+String(subtotal%BigInt(100)).padStart(2,"0");
  function change(item: Item, quantity: number) {
    if (!cart) return;
    start(async () => setMessage(await changeCart(item.id, quantity, item.price ?? 0, cart.revision)));
  }

  return <>
    {!bagView && items.length ? <ul className="sr-list retail-products">{items.map(item => {
      const quantity = saved.find(line => line.id === item.id)?.quantity ?? 0;
      return <li className="sr-list-item" key={item.id}>
        <div><strong>{displayProductName(item.title)}</strong><small>{item.label} · {peso.format((item.price ?? 0) / 100)}</small></div>
        <button disabled={!cart || pending || quantity >= (item.available ?? 0)} onClick={() => change(item, quantity + 1)}>Add to bag<span className="sr-only"> {displayProductName(item.title)}</span></button>
      </li>;
    })}</ul> : null}
    {!bagView && message && <p role="status">{message}</p>}
    {bagView && <div className="retail-bag">

      <p role="status">{message || (cart ? "Saved to your buyer account." : "Your bag is unavailable.")}</p>
      {saved.length ? <ul className="sr-list">{saved.map(line => <li className="sr-list-item" key={line.id}>
        <div><strong>{displayProductName(line.title)}</strong><small>{line.quantity} × {peso.format(line.price / 100)}</small></div>
        <div className="bag-line-actions"><button disabled={pending || line.quantity===1} aria-label={"Decrease quantity of "+displayProductName(line.title)} onClick={() => change({ ...line,label:"" },line.quantity-1)}>−</button>
        <button disabled={pending} aria-label={"Increase quantity of "+displayProductName(line.title)} onClick={() => change({ ...line,label:"" },line.quantity+1)}>+</button>
        <button disabled={pending} onClick={() => change({ ...line, label: "" }, 0)}>Remove<span className="sr-only"> {displayProductName(line.title)}</span></button></div>
      </li>)}</ul> : cart ? <p>Your bag is empty. <Link href="/portal" className="sr-link">Browse the shop</Link></p> : null}
      {saved.length > 0 && <p><strong>Item subtotal</strong> {subtotalLabel}</p>}
      {previous.length ? <details><summary>Previously saved in this browser</summary><ul>{previous.map(line =>
        <li key={line.id}>{line.quantity} × {displayProductName(line.title)}</li>)}</ul><p>Open the shop to add available items at today’s price.</p></details> : null}
    </div>}
  </>;
}
