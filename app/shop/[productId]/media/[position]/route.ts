import {createAdminClient} from "@/lib/supabase/admin";
export async function GET(_request:Request,{params}:{params:Promise<{productId:string;position:string}>}){
 const {productId,position}=await params;
 if(!/^[0-9a-f-]{36}$/i.test(productId)||!/^([1-9]|1[0-2])$/.test(position))return new Response(null,{status:404});
 const db=createAdminClient();if(!db)return new Response(null,{status:503});
 const result=await db.rpc("merch_public_media",{p_id:productId});
 const media=Array.isArray(result.data)?result.data.find(x=>x.kind==="photo"&&x.position===Number(position)):null;
 if(!media||result.error)return new Response(null,{status:404});
 const {data,error}=await db.storage.from("merch-product-media").download(media.path);
 if(error||!data)return new Response(null,{status:404});
 const mime=media.path.endsWith(".jpg")?"image/jpeg":media.path.endsWith(".png")?"image/png":"image/webp";
 return new Response(data,{headers:{"Content-Type":mime,"Cache-Control":"public,max-age=60","X-Content-Type-Options":"nosniff"}});
}
