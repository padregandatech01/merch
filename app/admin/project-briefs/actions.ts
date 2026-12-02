"use server";
import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/auth/authorization";
import { createAdminClient } from "@/lib/supabase/admin";
import { isUuid } from "@/lib/supplier-relations";

export async function assignBrief(form: FormData) {
  const staff = await requireAdmin();
  const approval = String(form.get("approval") ?? "");
  const qualification = String(form.get("qualification") ?? "");
  if (!isUuid(approval) || !isUuid(qualification)) redirect("/admin/project-briefs?result=invalid");
  const result = await createAdminClient()?.rpc("department_assign_approved_brief", {
    p_staff: staff.id, p_approval: approval, p_qualification: qualification
  });
  const state = result && !result.error && ["assigned", "qualification", "unavailable", "denied"].includes(result.data)
    ? result.data : "unavailable";
  if (state === "assigned") revalidatePath("/portal/supply");
  redirect("/admin/project-briefs?result=" + state);
}
