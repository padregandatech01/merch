import {Suspense} from "react";
import StorefrontLoading from "@/app/shop/storefront-loading";
import { redirect } from "next/navigation";
import SupplierPanel from "@/app/components/supplier-panel";
import Storefront from "@/app/shop/storefront";
import {parseFilters,loadStorefront} from "@/lib/portal/storefront-query";
import {requirePortal} from "@/lib/auth/authorization";
import {isSupplier} from "@/lib/portal/config";

export default async function DepartmentPortal({searchParams}:{searchParams:Promise<{error?:string;notice?:string;q?:string;page?:string;view?:string;category?:string;sort?:string;franchise?:string;min?:string;max?:string;specKey?:string;specValue?:string}>}){
 const identity=await requirePortal();
 const {user,account}=identity;
 const kind=account.account_type;
 if(isSupplier(kind)){
  const p=await searchParams;
  return <SupplierPanel identity={identity} description={kind==="wholesaler"?"Work with the store team on your wholesale application and sourcing questions.":"Work with the store team on your manufacturer application and production questions."}
   submitted={p.notice==="submitted"} failed={!!p.error}/>;
 }
 const params=await searchParams;
 if(params.view==="bag") redirect("/portal/bag?"+new URLSearchParams({q:params.q ?? "",page:params.page ?? "1"}));
 if(kind!=="buyer") redirect("/login?error=unauthorized");
 return <Suspense fallback={<StorefrontLoading buyer/>}><BuyerShop identity={identity} params={params}/></Suspense>;
}

async function BuyerShop({identity,params}:{identity:Awaited<ReturnType<typeof requirePortal>>;params:Record<string,unknown>}){
 const filters=parseFilters(params);const [catalog,cart]=await Promise.all([loadStorefront(filters,identity.user.id),identity.db.rpc("merch_buyer_cart")]);
 return <Storefront filters={filters} catalog={catalog} buyer={{name:identity.account.display_name,cart:cart.error?null:cart.data}}/>;
}
