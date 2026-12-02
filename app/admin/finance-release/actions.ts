"use server";
import { requireAdmin } from "@/lib/auth/authorization";
import { createClient } from "@/lib/supabase/server";
import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";

export async function decideRelease(form:FormData) {
  await requireAdmin();
  const field=(key:string)=>String(form.get(key)??"");
  const month=field("month");
  if(!/^\d{4}-(0[1-9]|1[0-2])$/.test(month)) redirect("/admin/finance-release");
  const approval=field("action")==="approve";
  const expires=field("expires");
  const db=await createClient();
  const result=await db.rpc("finance_release_decision",{
    p_action:field("action"),p_month:month+"-01",p_revision:Number(field("revision")),p_digest:field("digest"),
    p_through:field("through")||null,p_reconciliation:field("reconciliation"),p_disclosure:field("disclosure"),
    p_expires:approval && /^\d{4}-\d\d-\d\dT\d\d:\d\d$/.test(expires)?expires+":00+08:00":null
  });
  const state=result.error ? result.error.code==="42501"?"denied":"failed" : String(result.data);
  revalidatePath("/admin/finance-release");
  redirect("/admin/finance-release?"+new URLSearchParams({month,result:state}));
}
