"use server";
import { redirect } from "next/navigation";
import {isolatedAuth,activate,remembered,forget,clearRemembered} from "@/lib/supabase/remembered";
import { createClient } from "@/lib/supabase/server";
import { selfSignupTypes } from "@/lib/portal/config";
import { signedInEntry } from "@/lib/auth/signed-in-entry";

function validEmail(email: string) {
 return email.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
}
function configured() {
 return !!process.env.NEXT_PUBLIC_SUPABASE_URL && !!process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
}
export async function signIn(formData: FormData) {
 const identity = String(formData.get("email") ?? "").trim();
 const password = formData.get("password");
 const email = identity.toLowerCase() === "admin"
   ? (process.env.ADMIN_LOGIN_EMAIL)
   : identity;
 if (typeof email !== "string" || !validEmail(email) || typeof password !== "string" || !password || password.length > 1024) redirect("/login?error=invalid");
 if (!configured()) redirect("/login?error=configuration");
 const db = await createClient();
 const { error } = await db.auth.signInWithPassword({email: email.trim(), password});
 if (error) redirect("/login?error=invalid");
 const {data:{user},error:userError} = await db.auth.getUser();
 if (userError || !user?.email_confirmed_at) {
   await db.auth.signOut();
   redirect("/login?error=unconfirmed");
 }
 const {target}=await signedInEntry(db,user.id);
 if(target.startsWith("/login"))await db.auth.signOut();
 redirect(target);
}
export async function register(formData: FormData) {
 const email=String(formData.get("email")??"").trim().toLowerCase();
 const password=formData.get("password");
 const confirmation=formData.get("confirm_password");
 const accountType=String(formData.get("account_type")??"");
 if (!selfSignupTypes.includes(accountType) ||
    !validEmail(email) || typeof password!=="string" || password.length<12 || password.length>128 ||
    password!==confirmation) redirect("/register?error=invalid");
 if (!configured()) redirect("/register?error=configuration");
 const db=await createClient();
 const origin=process.env.APP_ORIGIN?.replace(/\/$/,"");
 const {data,error}=await db.auth.signUp({
   email,password,
   options:{
     data:{display_name:accountType==="buyer"?"Buyer":"Applicant",requested_portal_role:accountType},
     ...(origin ? {emailRedirectTo:origin+"/auth/confirm?next=/portal"} : {})
   }
 });
 if(error) redirect("/register?error=failed");
 if(data.session) redirect("/portal");
 redirect("/login?notice=check-email");
}
export async function signOut() {
 await clearRemembered();
 if(configured()) {
   const db=await createClient();
   await db.auth.signOut();
 }
 redirect("/login");
}

async function switchDestination(db:ReturnType<typeof isolatedAuth>,id:string){const {target}=await signedInEntry(db,id);return target.startsWith("/login")?null:target;}
function switchReady(){return !!process.env.NEXT_PUBLIC_SUPABASE_URL&&!!process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;}
export async function switchAccount(formData:FormData){
 if(!switchReady())redirect("/switch-account?error=configuration");
 const raw=String(formData.get("email")??"").trim(),password=formData.get("password"),email=raw.toLowerCase()==="admin"?process.env.ADMIN_LOGIN_EMAIL:raw;
 if(!email||email.length>254||!email.includes("@")||typeof password!=="string"||!password||password.length>1024)redirect("/switch-account?error=invalid");
 const db=isolatedAuth();const {data,error}=await db.auth.signInWithPassword({email,password});
 if(error||!data.session||!data.user?.email_confirmed_at)redirect("/switch-account?error=invalid");
 const target=await switchDestination(db,data.user.id);
 if(!target){await db.auth.signOut({scope:"local"});redirect("/switch-account?error=unauthorized");}
 const result=await activate(data.session,data.user,formData.get("remember")==="yes");
 if(result!=="ok"){await db.auth.signOut({scope:"local"});redirect("/switch-account?error="+result);}
 redirect(target);
}
export async function useRememberedAccount(formData:FormData){
 if(!switchReady())redirect("/switch-account?error=configuration");
 const id=String(formData.get("id")??"");const saved=await remembered(id);
 if(!saved)redirect("/switch-account?error=expired");
 const db=isolatedAuth();const {data,error}=await db.auth.refreshSession({refresh_token:saved.refresh});
 if(error||!data.session||data.user?.id!==id||!data.user.email_confirmed_at){await forget(id);redirect("/switch-account?error=expired");}
 const target=await switchDestination(db,id);
 if(!target){await forget(id);await db.auth.signOut({scope:"local"});redirect("/switch-account?error=unauthorized");}
 const result=await activate(data.session,data.user,true);
 if(result!=="ok"){await forget(id);await db.auth.signOut({scope:"local"});redirect("/switch-account?error="+result);}
 redirect(target);
}
export async function removeRememberedAccount(formData:FormData){const id=String(formData.get("id")??"");const saved=await remembered(id);if(saved){await forget(id);if(switchReady()){const db=isolatedAuth();const {data,error}=await db.auth.refreshSession({refresh_token:saved.refresh});if(!error&&data.user?.id===id)await db.auth.signOut({scope:"local"});}}redirect("/switch-account");}
