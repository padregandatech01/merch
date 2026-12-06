import "server-only";
import {cookies} from "next/headers";
import {createClient as detachedClient,type Session,type User} from "@supabase/supabase-js";
import {createClient} from "./server";
const prefix="__Host-loxada-remembered-";
const ttl=24*60*60;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type Saved={id:string;email:string;refresh:string;until:number};
export function isolatedAuth(){return detachedClient(process.env.NEXT_PUBLIC_SUPABASE_URL!,process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY!,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});}
async function records(){const jar=await cookies();const out:Saved[]=[];for(const c of jar.getAll()){if(!c.name.startsWith(prefix))continue;try{const v=JSON.parse(Buffer.from(c.value,"base64url").toString("utf8")) as Saved;if(uuid.test(v.id)&&c.name===prefix+v.id&&typeof v.email==="string"&&v.email.length<=254&&typeof v.refresh==="string"&&v.refresh.length>0&&v.refresh.length<=2048&&Number.isFinite(v.until)&&v.until>Date.now()&&v.until<=Date.now()+ttl*1000)out.push(v);}catch{/* malformed slot */}}return out.slice(0,4);}
export async function savedAccounts(){return (await records()).map(({id,email})=>({id,email}));}
export async function remembered(id:string){return (await records()).find(r=>r.id===id);}
export async function forget(id:string){if(uuid.test(id)){const jar=await cookies();jar.set(prefix+id,"",{httpOnly:true,secure:true,sameSite:"strict",path:"/",maxAge:0});}}
export async function clearRemembered(){const jar=await cookies();for(const c of jar.getAll())if(c.name.startsWith(prefix)&&uuid.test(c.name.slice(prefix.length)))await forget(c.name.slice(prefix.length));}
export async function activeIdentity(){const db=await createClient();const {data:{user},error}=await db.auth.getUser();return error?null:user;}
export async function activate(session:Session,user:User,keepCurrent:boolean){
 const db=await createClient();const {data:{user:current},error}=await db.auth.getUser();
 const currentId=!error&&current?.id!==user.id?current?.id:undefined;
 let previous:Saved|undefined;
 if(keepCurrent&&currentId&&current?.email){const {data:{session:old}}=await db.auth.getSession();if(old?.user.id===currentId&&old.refresh_token&&old.refresh_token.length<=2048){previous={id:currentId,email:current.email,refresh:old.refresh_token,until:Date.now()+ttl*1000};}}
 const existing=(await records()).filter(x=>x.id!==user.id&&x.id!==currentId);
 if(previous&&existing.length>=4)return "limit";
 const {data,error:installError}=await db.auth.setSession({access_token:session.access_token,refresh_token:session.refresh_token});
 if(installError||data.user?.id!==user.id)return "session";
 await forget(user.id);
 if(currentId)await forget(currentId);
 if(previous){const jar=await cookies();jar.set(prefix+previous.id,Buffer.from(JSON.stringify(previous)).toString("base64url"),{httpOnly:true,secure:true,sameSite:"strict",path:"/",maxAge:ttl});}
 return "ok";
}
