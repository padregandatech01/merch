import { NextRequest, NextResponse } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { readSelection } from "@/lib/admin/inventory-selection";

function response(body: unknown,status: number) {
  return NextResponse.json(body,{status,headers:{"Cache-Control":"private, no-store"}});
}
export async function GET(request: NextRequest) {
  const db = await createClient();
  const identity = await db.auth.getUser();
  if (!identity.data.user?.email_confirmed_at) return response(null,401);
  const selection = readSelection(Object.fromEntries(request.nextUrl.searchParams));
  if (request.nextUrl.searchParams.get("day") && !selection.day) return response(null,400);
  // The RPC independently checks current department staff authority and email confirmation.
  const result = await db.rpc("merch_inventory_snapshot",{
    p_day:selection.day || null,p_sku:selection.sku || null,p_warehouse:selection.warehouse || null,
  });
  if (result.error || !result.data) return response(null,result.error?.code==="42501" ? 403 : 503);
  return response({selection,data:result.data},200);
}
