import {redirect} from "next/navigation";
import {requirePortal} from "@/lib/auth/authorization";
import CustomerCatalog from "@/app/components/customer-catalog";
export default async function Bag(){
 const {account}=await requirePortal();if(account.account_type!=="buyer")redirect("/portal");
 return <CustomerCatalog displayName={account.display_name}/>;
}
