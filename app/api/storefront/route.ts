import {NextResponse} from "next/server";
import {createClient} from "@/lib/supabase/server";
import {parseFilters,loadStorefront} from "@/lib/portal/storefront-query";

export const dynamic="force-dynamic";
const headers={"Cache-Control":"private, no-store"};
export async function GET(request:Request){
 const params=new URL(request.url).searchParams;
 let actor:string|null=null;
 if(params.get("buyer")==="1"){
  const db=await createClient();
  const {data:{user},error}=await db.auth.getUser();
  if(error||!user?.email_confirmed_at)return NextResponse.json({error:"Sign in required"},{status:401,headers});
  const {data:account,error:accountError}=await db.from("portal_accounts").select("account_type,status").eq("user_id",user.id).maybeSingle();
  if(accountError||account?.account_type!=="buyer"||account.status!=="active")return NextResponse.json({error:"Buyer access required"},{status:403,headers});
  actor=user.id;
 }
 const filters=parseFilters(Object.fromEntries(params));
 const catalog=await loadStorefront(filters,actor);
 if(!catalog)return NextResponse.json({error:"Catalog unavailable"},{status:503,headers});
 return NextResponse.json({filters,catalog},{headers});
}
