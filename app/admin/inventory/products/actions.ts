"use server";
import {redirect} from "next/navigation";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import {uuid,integer} from "@/lib/portal/procurement-operations";
export async function decideProduct(f:FormData){
 await requireAdmin();
 const id=uuid(f.get("terms")),key=uuid(f.get("key")),rev=integer(f.get("revision"),0,2147483647),op=f.get("action"),reason=String(f.get("reason")??"").trim();
 const path="/admin/inventory/products";
 if(!id||!key||rev===null||typeof op!=="string"||!["publish","pause","withdraw"].includes(op)||reason.length<1||reason.length>240||f.get("confirmed")!=="yes")redirect(path+"?result=error");
 const db=await createClient();const r=await db.rpc("merch_product_decision",{p_terms:id,p_expected:rev,p_action:op,p_key:key,p_reason:reason});
 redirect(path+"?result="+(!r.error&&r.data==="recorded"?"saved":"error"));
}
