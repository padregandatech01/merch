"use server";

import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/auth/authorization";
import { createClient } from "@/lib/supabase/server";
import { isUuid } from "@/lib/supplier-relations";

export async function decideProduct(form: FormData) {
  await requireAdmin();
  const terms = String(form.get("terms") ?? "");
  const key = String(form.get("key") ?? "");
  const action = String(form.get("decision") ?? "");
  const revision = Number(form.get("revision"));
  const reason = String(form.get("reason") ?? "").trim();
  if (!isUuid(terms) || !isUuid(key) || !["publish", "pause", "withdraw"].includes(action) ||
    !Number.isSafeInteger(revision) || revision < 0 || !reason || reason.length > 240) redirect("/admin/products?result=invalid");
  const db = await createClient();
  const { data, error } = await db.rpc("merch_product_decision", {
    p_terms: terms, p_expected: revision, p_action: action, p_key: key, p_reason: reason
  });
  if (error || data !== "recorded") redirect("/admin/products?result=failed");
  revalidatePath("/shop");
  revalidatePath("/portal");
  redirect("/admin/products?result=recorded");
}
