import Link from "next/link";
import {createClient} from "@/lib/supabase/server";
import "./customer-activity.css";
const tasks=[["pending_orders","Awaiting payment","/portal/orders"],["orders_to_dispatch","Preparing orders","/portal/orders"],["orders_in_transit","In transit","/portal/orders"],["open_support","Open support requests","/portal/orders"]] as const;
export default async function CustomerActivity(){
 const db=await createClient();const {data,error}=await db.rpc("merch_customer_overview");
 const raw:Record<string,unknown>=!error&&data&&typeof data==="object"&&!Array.isArray(data)?data:{};
 const n=(key:string)=>typeof raw[key]==="number"&&Number.isSafeInteger(raw[key])&&(raw[key] as number)>=0?raw[key] as number:null;
 const fmt=(key:string)=>{const v=n(key);return v===null?"—":v.toLocaleString("en-PH");};
 return <section className="customer-activity merch" aria-label="My order activity">
 <header><h2>My order activity</h2><Link href="/portal/orders">Order history →</Link></header>
 {error&&<p role="status">Activity is temporarily unavailable.</p>}
 <div className="customer-activity-items">{tasks.map(([key,label,href])=><Link key={key} href={href}><strong>{fmt(key)}</strong><span>{label}</span></Link>)}</div>
 <p className="customer-activity-note">Partially fulfilled orders can appear in more than one status.</p>
 </section>;
}
