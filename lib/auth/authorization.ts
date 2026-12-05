import {redirect} from "next/navigation";
import {createClient} from "@/lib/supabase/server";
import {isSupplier} from "@/lib/portal/config";
import {signedInEntry} from "./signed-in-entry";
function assertConfigured() {
 if(!process.env.NEXT_PUBLIC_SUPABASE_URL || !process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY) redirect("/login?error=configuration");
}
export async function requireAdmin() {
 assertConfigured();
 const db=await createClient();
 const {data:{user},error}=await db.auth.getUser();
 if(error || !user?.email_confirmed_at) redirect("/login");
 const {data:staff,error:roleError}=await db.from("staff_roles").select("role").eq("user_id",user.id).maybeSingle();
 if(roleError || staff?.role!=="dept_admin") redirect("/login?error=unauthorized");
 return user;
}
export async function requirePortal() {
 assertConfigured();
 const db=await createClient();
 const {data:{user},error}=await db.auth.getUser();
 if(error||!user?.email_confirmed_at)redirect("/login");
 const {target,account}=await signedInEntry(db,user.id);
 if(target!=="/portal"||!account)redirect(target==="/portal"?"/login?error=unauthorized":target);
 return {user,account,db};
}
export async function redirectSignedIn() {
 if(!process.env.NEXT_PUBLIC_SUPABASE_URL||!process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY)return;
 const db=await createClient();
 const {data:{user},error}=await db.auth.getUser();
 if(error||!user?.email_confirmed_at)return;
 const {target}=await signedInEntry(db,user.id);
 // Do not redirect /login to itself when identity or authority is unavailable.
 if(!target.startsWith("/login"))redirect(target);
}

export async function requireSupplierPortal(checkApproval = false) {
 const identity = await requirePortal();
 if (isSupplier(identity.account.account_type)) {
  if (checkApproval) {
   const {data,error}=await identity.db.from("supplier_applications").select("status").eq("user_id",identity.user.id).maybeSingle();
   if(error || data?.status!=="verified") redirect("/portal/application");
  }
  return identity;
 }
 const { db, user, account } = identity;
 const { data: relationship, error } = await db.from("supplier_relationships")
  .select("supplier_type,status").eq("user_id",user.id).maybeSingle();
 if (error || relationship?.status !== "completed" || !isSupplier(relationship.supplier_type)) redirect("/portal/supplier");
 if (checkApproval) {
  const { data, error } = await db.from("supplier_applications").select("status").eq("user_id",user.id).maybeSingle();
  if (error || data?.status !== "verified") redirect("/portal/application");
 }
 return { ...identity, account: { ...account, account_type: relationship.supplier_type } };
}
