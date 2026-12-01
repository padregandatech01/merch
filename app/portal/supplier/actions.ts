"use server";
import { redirect } from "next/navigation";
import { requirePortal } from "@/lib/auth/authorization";
import { isSupplier } from "@/lib/portal/config";
import { createAdminClient } from "@/lib/supabase/admin";

export async function beginSupplierApplication(form: FormData) {
 const { user } = await requirePortal();
 const kind = String(form.get("role") ?? "");
 if (!isSupplier(kind)) redirect("/portal/supplier?error=role");
 const result = await createAdminClient()?.rpc("begin_customer_supplier_application", { p_actor: user.id, p_kind: kind });
 if (result?.error || result?.data !== "ready") redirect("/portal/supplier?error=existing");
 redirect("/portal/application");
}
