import "server-only";
import {createAdminClient} from "@/lib/supabase/admin";
export async function readPhoto(file:File){
 if(file.size<12||file.size>4*1024*1024)return null;
 const bytes=new Uint8Array(await file.arrayBuffer());
 const ext=bytes[0]===255&&bytes[1]===216&&bytes[2]===255?"jpg":bytes.slice(0,8).every((v,i)=>v===[137,80,78,71,13,10,26,10][i])?"png":String.fromCharCode(...bytes.slice(0,4))==="RIFF"&&String.fromCharCode(...bytes.slice(8,12))==="WEBP"?"webp":null;
 if(!ext)return null;
 return {bytes,ext,type:ext==="jpg"?"image/jpeg":ext==="png"?"image/png":"image/webp"};
}
export async function mediaStorage(){
 const service=createAdminClient();if(!service)return null;
 const bucket="merch-product-media";const existing=await service.storage.getBucket(bucket);
 if(existing.data?.public)return null;
 if(existing.error){const created=await service.storage.createBucket(bucket,{public:false,fileSizeLimit:4194304,allowedMimeTypes:["image/jpeg","image/png","image/webp"]});if(created.error)return null;}
 return service.storage.from(bucket);
}
