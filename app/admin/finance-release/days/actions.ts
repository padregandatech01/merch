"use server";
import {redirect} from "next/navigation";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";

const dateFormat = /^\d{4}-\d{2}-\d{2}$/;
export async function closeDay(form: FormData) {
  await requireAdmin();
  const day = String(form.get("day") ?? "");
  const digest = String(form.get("digest") ?? "");
  const reference = String(form.get("reference") ?? "").trim();
  if (!dateFormat.test(day) || !/^[a-f0-9]{64}$/.test(digest) || !reference || reference.length > 300) {
    redirect("/admin/finance-release/days?result=failed");
  }
  const db = await createClient();
  const result = await db.rpc("confirm_commercial_day",{p_day:day,p_digest:digest,p_ref:reference});
  redirect("/admin/finance-release/days?" + new URLSearchParams({day,result:result.error?"failed":"closed"}));
}
