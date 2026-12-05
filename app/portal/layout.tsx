import {requirePortal} from "@/lib/auth/authorization";
import {customerType,supplierTypes} from "@/lib/portal/config";
import {linkedWorkspace} from "@/lib/auth/route-policy";
import PortalChrome from "@/app/components/portal-chrome";
import "./portal-chrome.css";
export default async function Layout({children}:{children:React.ReactNode}){
 const {account,user,db}=await requirePortal();
 const result=account.account_type===customerType?await db.from("supplier_relationships").select("supplier_type,status").eq("user_id",user.id).maybeSingle():null;
 const relationship=result&&!result.error?result.data:null;
 const switchDestination=linkedWorkspace(account.account_type,customerType,supplierTypes,relationship);
 const linkedType=switchDestination==="/portal/supplier/overview"?relationship?.supplier_type??null:null;
 return <PortalChrome identity={{accountType:account.account_type,displayName:account.display_name??"Account",linkedType,switchDestination}}>{children}</PortalChrome>;
}
