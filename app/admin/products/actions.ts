"use server";

import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { requireAdmin } from "@/lib/auth/authorization";
import { createClient } from "@/lib/supabase/server";
import { isUuid } from "@/lib/supplier-relations";

export async function decideProduct(form: FormData) {
  await requireAdmin();
  const terms = String(form.get("terms") ?? "");
  const key = String(form.get("key") ?? "");
  const action = String(form.get("decision") ?? "");
  const revision = Number(form.get("revision"));
  const reason = String(form.get("reason") ?? "").trim();
  if (!isUuid(terms) || !isUuid(key) || !["publish", "pause", "withdraw"].includes(action) ||
    !Number.isSafeInteger(revision) || revision < 0 || !reason || reason.length > 240) redirect("/admin/products?result=invalid");
  const db = await createClient();
  const { data, error } = await db.rpc("merch_product_decision", {
    p_terms: terms, p_expected: revision, p_action: action, p_key: key, p_reason: reason
  });
  if (error || data !== "recorded") redirect("/admin/products?result=failed");
  revalidatePath("/shop");
  revalidatePath("/portal");
  redirect("/admin/products?result=recorded");
}

export async function approvePhoto(form:FormData) {
 await requireAdmin();
 const terms=String(form.get("terms")??"");const position=Number(form.get("position"));const alt=String(form.get("alt")??"").trim();const evidence=String(form.get("evidence")??"").trim();const file=form.get("image");
 if(!isUuid(terms)||!Number.isInteger(position)||position<1||position>12||!alt||alt.length>240||!evidence||evidence.length>300||!(file instanceof File)||file.size<12||file.size>4*1024*1024)redirect("/admin/products?result=photo-invalid");
 const bytes=new Uint8Array(await file.arrayBuffer());
 const ext=bytes[0]===255&&bytes[1]===216&&bytes[2]===255?"jpg":bytes.slice(0,8).every((v,i)=>v===[137,80,78,71,13,10,26,10][i])?"png":String.fromCharCode(...bytes.slice(0,4))==="RIFF"&&String.fromCharCode(...bytes.slice(8,12))==="WEBP"?"webp":null;
 if(!ext)redirect("/admin/products?result=photo-invalid");
 const {createAdminClient}=await import("@/lib/supabase/admin");
 const service=createAdminClient();if(!service)redirect("/admin/products?result=photo-failed");
 const bucket="merch-product-media";const existing=await service.storage.getBucket(bucket);
 if(existing.error){const created=await service.storage.createBucket(bucket,{public:false,fileSizeLimit:4194304,allowedMimeTypes:["image/jpeg","image/png","image/webp"]});if(created.error)redirect("/admin/products?result=photo-failed");}
 const path=terms+"/"+crypto.randomUUID()+"."+ext;const type=ext==="jpg"?"image/jpeg":ext==="png"?"image/png":"image/webp";
 const uploaded=await service.storage.from(bucket).upload(path,bytes,{contentType:type,upsert:false});
 if(uploaded.error)redirect("/admin/products?result=photo-failed");
 const db=await createClient();const saved=await db.rpc("merch_approve_product_photo",{p_terms:terms,p_path:path,p_alt:alt,p_position:position,p_evidence:evidence});
 if(saved.error){await service.storage.from(bucket).remove([path]);redirect("/admin/products?result=photo-failed");}
 revalidatePath("/shop");revalidatePath("/portal");redirect("/admin/products?result=photo-saved");
}

export async function approveSupplierPhoto(form:FormData){
 await requireAdmin();
 const terms=String(form.get("terms")??"");const alt=String(form.get("alt")??"").trim();const evidence=String(form.get("evidence")??"").trim();
 if(!isUuid(terms)||!alt||alt.length>240||!evidence||evidence.length>300)redirect("/admin/products?result=photo-invalid");
 const db=await createClient();const source=await db.rpc("merch_supplier_photo_source",{p_terms:terms});
 if(source.error||typeof source.data!=="string")redirect("/admin/products?result=photo-failed");
 const {mediaStorage}=await import("@/lib/portal/merch-media");const storage=await mediaStorage();if(!storage)redirect("/admin/products?result=photo-failed");
 const ext=source.data.split(".").pop();if(!ext||!["jpg","png","webp"].includes(ext))redirect("/admin/products?result=photo-invalid");
 const path=terms+"/"+crypto.randomUUID()+"."+ext;const copied=await storage.copy(source.data,path);
 if(copied.error)redirect("/admin/products?result=photo-failed");
 const saved=await db.rpc("merch_approve_product_photo",{p_terms:terms,p_path:path,p_alt:alt,p_position:1,p_evidence:evidence});
 if(saved.error){await storage.remove([path]);redirect("/admin/products?result=photo-failed");}
 revalidatePath("/shop");revalidatePath("/portal");redirect("/admin/products?result=photo-saved");
}
