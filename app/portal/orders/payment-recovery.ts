"use server";
import {redirect} from "next/navigation";
import {revalidatePath} from "next/cache";
import {requirePortal} from "@/lib/auth/authorization";
import {recoverXenditOrderPayment} from "@/lib/payments/xendit";
const path="/portal/orders";
export async function checkOrderPayment(form:FormData){
 const {user,account}=await requirePortal();
 if(account.account_type!=="buyer")redirect("/portal");
 const order=form.get("order");
 if(typeof order!=="string"||!(/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i).test(order))redirect(path);
 const result=await recoverXenditOrderPayment(user.id,order.toLowerCase());
 revalidatePath(path);
 const notice=result==="updated"?"payment-updated":result==="pending"?"payment-pending":result==="ended"?"payment-ended":"payment-unavailable";
 redirect(path+"?"+new URLSearchParams({id:order.toLowerCase(),notice}).toString());
}
