import "server-only";
import {createClient} from "@/lib/supabase/server";
import {customerType,supplierTypes,invitationTypes,isSupplier} from "@/lib/portal/config";
import {destination} from "./route-policy";
type Db=Awaited<ReturnType<typeof createClient>>;
export async function signedInEntry(db:Db,userId:string){
 const staff=await db.from("staff_roles").select("role").eq("user_id",userId).maybeSingle();
 const account=staff.error||staff.data?null:await db.from("portal_accounts").select("user_id,account_type,display_name,status").eq("user_id",userId).maybeSingle();
 const relation=account?.data&&isSupplier(account.data.account_type)?await db.from("supplier_relationships").select("supplier_type,status").eq("user_id",userId).maybeSingle():null;
 const target=destination({confirmed:true,staffError:!!staff.error,staffRole:staff.data?.role??null,accountError:!!account?.error,accountType:account?.data?.account_type??null,accountStatus:account?.data?.status??null,relationshipError:!!relation?.error,relationship:relation?.data??null},{customer:customerType,suppliers:supplierTypes,requiredRelationship:invitationTypes});
 return {target,account:account?.data??null};
}
