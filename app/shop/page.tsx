import Storefront from "./storefront";
import {parseFilters,loadStorefront} from "@/lib/portal/storefront-query";
export default async function PublicOffers({searchParams}:{searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const filters=parseFilters(await searchParams);const catalog=await loadStorefront(filters);
 return <Storefront filters={filters} catalog={catalog}/>;
}
