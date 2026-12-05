"use server";
import {redirect} from "next/navigation";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import {uuid,price,manila} from "@/lib/portal/procurement-operations";
export async function intake(f:FormData){
 await requireAdmin();
 const s=(k:string)=>String(f.get(k)??"").trim(),id=uuid(s("delivery")),back="/admin/inventory/intake?"+new URLSearchParams(id?{delivery:id}:{}),go=(r:string)=>redirect(back+(id?"&":"")+"result="+r);
 if(!id||f.get("confirmed")!=="yes")return go("error");
 const db=await createClient();
 if(s("op")==="receive"){
  const cost=price(s("cost"));
  if(cost===null||!s("warehouse")||["ownership","eligibility","finance"].some(k=>!s(k)||s(k).length>200))return go("error");
  const r=await db.rpc("merch_receive_accepted_stock",{p_delivery:id,p_warehouse:s("warehouse"),p_ownership:s("ownership"),p_eligibility:s("eligibility"),p_unit_cost:cost,p_finance:s("finance")});
  return go(!r.error&&r.data?"saved":"error");
 }
 if(s("op")==="terms"){
  const key=uuid(s("key")),retail=price(s("price")),net=price(s("net"),true),from=manila(s("from")),until=manila(s("until"));
  if(!key||retail===null||net===null||net>retail||!from||!until||Date.parse(from)>=Date.parse(until)||!s("lot")||!s("title")||s("title").length>180||!["Art prints","Apparel"].includes(s("category"))||["rights","price_ref"].some(k=>!s(k)||s(k).length>200))return go("error");
  const r=await db.rpc("merch_prepare_received_product",{p_id:key,p_delivery:id,p_lot:s("lot"),p_title:s("title"),p_category:s("category"),p_price:retail,p_net:net,p_rights:s("rights"),p_price_ref:s("price_ref"),p_from:from,p_until:until});
  return go(!r.error&&r.data?"terms":"error");
 }
 return go("error");
}
