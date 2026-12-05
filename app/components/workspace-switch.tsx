import Link from "next/link";
import {requirePortal} from "@/lib/auth/authorization";
import {customerType,supplierTypes} from "@/lib/portal/config";
import {linkedWorkspace} from "@/lib/auth/route-policy";
// Separate explicit workspace switch, never shown to a customer without a supplier relationship.
export default async function WorkspaceSwitch({from}:{from:"customer"|"supplier"}){
 const {user,account,db}=await requirePortal();
 if(account.account_type!==customerType)return null;
 const {data,error}=await db.from("supplier_relationships").select("supplier_type,status").eq("user_id",user.id).maybeSingle();
 const destination=linkedWorkspace(account.account_type,customerType,supplierTypes,error?null:data);
 if(!destination)return null;
 return from==="supplier"?<Link href="/portal">Switch to customer account</Link>:<Link href={destination}>Switch to {destination==="/invitation"?"supplier invitation":"supplier account"}</Link>;
}
