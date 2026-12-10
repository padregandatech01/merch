import {createAdminClient} from "@/lib/supabase/admin";
export type Filters={q:string;category:string;sort:string;page:number;min:string;max:string;specKey:string;specValue:string};
export type Offer={id:string;title:string;label:string;price:number|null;demo?:boolean;available?:number;franchise?:string|null;mediaKind?:string|null};
export type Catalog={items:Offer[];categories:string[];pageCount:number;canSort:boolean;facets:{key:string;label:string;values:string[]}[]};
export const defaultFilters:Filters={q:"",category:"",sort:"name",page:1,min:"",max:"",specKey:"",specValue:""};
function read(v:unknown,max:number){return typeof v==="string"?v.slice(0,max):"";}
function price(v:unknown){const s=read(v,10);return /^\d{1,7}(\.\d{1,2})?$/.test(s)?s:"";}
export function parseFilters(p:Record<string,unknown>):Filters{
 return {q:read(p.q,100).trim(),category:read(p.category,200),sort:["name","name-desc","price-low","price-high","newest"].includes(String(p.sort))?String(p.sort):"name",page:Math.max(1,Math.min(100000,Number.isInteger(Number(p.page))?Number(p.page):1)),min:price(p.min),max:price(p.max),specKey:read(p.specKey,100),specValue:read(p.specValue,240)};
}
export async function loadStorefront(filters:Filters,actor:string|null=null):Promise<Catalog|null>{
 const f=filters;const db=createAdminClient();if(!db)return null;
 const {data,error}=await db.rpc("merch_storefront_query",{p_actor:actor,p_query:f.q,p_category:f.category,p_sort:f.sort,p_page:f.page,p_franchise:"",p_min:f.min?Math.round(Number(f.min)*100):null,p_max:f.max?Math.round(Number(f.max)*100):null,p_spec_key:f.specKey,p_spec_value:f.specValue});
 if(error||!data||!Array.isArray(data.items)||!Array.isArray(data.categories)||!Array.isArray(data.facets)||!Number.isSafeInteger(data.total)||data.total<0)return null;
 const items:Offer[]=data.items.map((item:Offer)=>({id:item.id,title:item.title,label:item.label,price:item.price,demo:item.demo,franchise:item.franchise,mediaKind:item.mediaKind,...(actor?{available:item.available}:{})}));
 return {items,categories:data.categories,facets:data.facets,pageCount:Math.max(1,Math.ceil(data.total/24)),canSort:data.total>1};
}
