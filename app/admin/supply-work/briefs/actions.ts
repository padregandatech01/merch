"use server";
import {redirect} from "next/navigation";
import {requireAdmin} from "@/lib/auth/authorization";
import {createAdminClient} from "@/lib/supabase/admin";
import {uuid} from "@/lib/portal/procurement-operations";
export async function assignBrief(f:FormData){
 const staff=await requireAdmin(),db=createAdminClient(),approval=uuid(f.get("approval")),qualification=uuid(f.get("qualification")),path="/admin/supply-work/briefs";
 if(!db||!approval||!qualification||f.get("confirmed")!=="yes")redirect(path+"?result=error");
 const r=await db.rpc("department_assign_approved_brief",{p_staff:staff.id,p_approval:approval,p_qualification:qualification});
 redirect(path+"?result="+(!r.error&&r.data==="assigned"?"saved":"error"));
}
