import {createAdminClient} from "@/lib/supabase/admin";
import Storefront,{type Catalog,type Filters} from "./storefront";

export default async function PublicOffers({searchParams}:{searchParams:Promise<{q?:string;category?:string;sort?:string;page?:string}>}){
 const params=await searchParams;
 const filters:Filters={
  q:typeof params.q==="string"?params.q.trim().slice(0,100):"",
  category:typeof params.category==="string"?params.category.slice(0,200):"",
  sort:params.sort==="price-low"||params.sort==="price-high"?params.sort:"name",
  page:typeof params.page==="string"&&/^\d{1,6}$/.test(params.page)?Math.max(1,Math.min(100000,Number(params.page))):1
 };
 const result=await createAdminClient()?.rpc("merch_public_storefront",{p_query:filters.q,p_category:filters.category,p_sort:filters.sort,p_page:filters.page});
 const data=result?.data;
 const catalog:Catalog|null=!result?.error&&data&&Array.isArray(data.items)&&Array.isArray(data.categories)&&typeof data.total==="number"?data:null;
 return <Storefront filters={filters} catalog={catalog}/>;
}
