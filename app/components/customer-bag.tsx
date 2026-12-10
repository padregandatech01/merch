"use client";
import Link from "next/link";
import {useRouter} from "next/navigation";
import {displayProductName} from "@/lib/portal/product-display";
import {changeCart} from "@/app/actions/cart";
import {useState,useTransition} from "react";

type Saved={id:string;title:string;price:number;quantity:number};
const peso=new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"});
export default function CustomerBag({cart}:{cart:{revision:number;lines:Saved[]}|null}){
 const router=useRouter();const [pending,start]=useTransition();const [message,setMessage]=useState("");
 const saved=cart?.lines??[];
 const subtotal=saved.reduce((sum,line)=>sum+BigInt(line.price)*BigInt(line.quantity),BigInt(0));
 const subtotalLabel="₱"+(subtotal/BigInt(100)).toLocaleString("en-PH")+"."+String(subtotal%BigInt(100)).padStart(2,"0");
 function change(item:Saved,quantity:number){if(!cart)return;start(async()=>{setMessage(await changeCart(item.id,quantity,item.price,cart.revision));router.refresh();});}
 return <div className="retail-bag">
 {message&&<p role="status">{message}</p>}
 {!cart?<p role="alert">Your bag could not be loaded. <button type="button" onClick={()=>router.refresh()}>Try again</button></p>:saved.length?<ul className="sr-list">{saved.map(line=><li className="sr-list-item" key={line.id}>
 <div><strong>{displayProductName(line.title)}</strong><small>{line.quantity} × {peso.format(line.price/100)}</small></div>
 <div className="bag-line-actions"><button disabled={pending||line.quantity===1} aria-label={"Decrease quantity of "+displayProductName(line.title)} onClick={()=>change(line,line.quantity-1)}>−</button><button disabled={pending} aria-label={"Increase quantity of "+displayProductName(line.title)} onClick={()=>change(line,line.quantity+1)}>+</button><button disabled={pending} onClick={()=>change(line,0)}>Remove<span className="sr-only"> {displayProductName(line.title)}</span></button></div>
 </li>)}</ul>:<p>Your bag is empty. <Link href="/portal" className="sr-link">Browse the shop</Link></p>}
 {saved.length>0&&<p><strong>Item subtotal</strong> {subtotalLabel}</p>}
 </div>;
}
