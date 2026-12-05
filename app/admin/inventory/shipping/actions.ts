"use server";
import {redirect} from "next/navigation";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import {rateInput,reviewInput} from "@/lib/portal/shipping-rates";
const path="/admin/inventory/shipping?result=";
export async function recordRate(form:FormData){
 await requireAdmin();
 if(form.get("confirmed")!=="yes")redirect(path+"error");
 const db=await createClient(),op=form.get("op");
 if(op==="propose"){
  const v=rateInput(Object.fromEntries(form.entries()));if(!v)redirect(path+"error");
  const r=await db.rpc("merch_propose_shipping_rate",{p_id:v.id,p_postal:v.postal,p_municipality:v.municipality,p_warehouse:v.warehouse,p_carrier:v.carrier,p_provider:v.provider,p_fee:v.fee,p_units:v.units,p_from:v.from,p_until:v.until,p_carrier_ref:v.carrierRef});
  redirect(path+(!r.error&&r.data===true?"proposed":"error"));
 }
 const v=reviewInput(form.get("id"),op,form.get("evidence"));if(!v)redirect(path+"error");
 const r=v.op==="revoke"?await db.rpc("merch_revoke_shipping_rate",{p_id:v.id,p_reason:v.evidence}):await db.rpc("merch_review_shipping_rate",{p_id:v.id,p_outcome:v.op,p_evidence:v.evidence});
 redirect(path+(!r.error&&r.data===true?v.op:"error"));
}
