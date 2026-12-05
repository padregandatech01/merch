import Link from "next/link";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import "./workdesk.css";
import {Truck,PackageCheck,Inbox,Boxes,ArrowRight,Factory,ChartColumn} from "lucide-react";
export default async function Page(){
 await requireAdmin();const db=await createClient();const {data,error}=await db.rpc("merch_admin_overview");
 const counts:Record<string,unknown>=!error&&data&&typeof data==="object"&&!Array.isArray(data)?data:{};
 const n=(k:string)=>typeof counts[k]==="number"&&Number.isSafeInteger(counts[k])&&(counts[k] as number)>=0?counts[k] as number:null;
 const fmt=(k:string)=>n(k)?.toLocaleString("en-PH")??"—";
 const stamp=typeof counts.observed_at==="string"&&Number.isFinite(Date.parse(counts.observed_at))?new Intl.DateTimeFormat("en-PH",{dateStyle:"medium",timeStyle:"short",timeZone:"Asia/Manila"}).format(new Date(counts.observed_at)):null;

 const flow=[{k:"orders_to_dispatch",label:"To dispatch",href:"/admin/orders",icon:PackageCheck},{k:"orders_in_transit",label:"In transit",href:"/admin/orders",icon:Truck},{k:"open_support",label:"Open support requests",href:"/admin/order-support",icon:Inbox},{k:"return_requests",label:"Open returns",href:"/admin/order-support",icon:Boxes}];
 return <main className="store-desk"><header className="sd-head"><div><p>STORE OPERATIONS</p><h1>Store overview</h1><span>{stamp?"Updated "+stamp+" PHT":"Live counts unavailable"}</span></div><Link href="/admin/orders" className="sd-primary">Manage orders <ArrowRight size={17}/></Link></header>
 {error&&<p className="sd-alert" role="alert">Work counts unavailable. Open a workspace to review its records.</p>}
 <section className="sd-fulfillment"><h2>Fulfillment & customer support</h2><div className="sd-stations">{flow.map(({k,label,href,icon:Icon})=><Link href={href} key={k}><Icon size={21} aria-hidden/><span>{label}</span><strong>{fmt(k)}</strong></Link>)}</div><p className="sd-note">Dispatch and transit count orders; support and returns count requests. Counts can overlap.</p></section>
 <section className="sd-supply"><div className="sd-section-heading"><h2><Factory size={20}/>Procurement desk</h2><Link href="/admin/supply-work">Supply submissions <ArrowRight size={16}/></Link></div><div className="sd-table-wrap"><table><thead><tr><th scope="col">Queue</th><th scope="col">Records</th><th scope="col">Workspace</th></tr></thead><tbody>{[
 ["Unread supplier conversations","unread_conversations","/admin/relations","Messages"],["Pending applications","pending_applications","/admin/onboarding","Applications"],["Accepted invitations","accepted_invitations","/admin/relations","Invitations"],["Submitted offers","submitted_items","/admin/supply-work","Submissions"],["Deliveries to review","deliveries_to_review","/admin/contracts","Contracts"],["Awaiting transfer","settlements_to_transfer","/admin/settlements","Settlements"],["Awaiting reconciliation","settlements_to_reconcile","/admin/settlements","Settlements"],["Settlement mismatches","settlement_mismatches","/admin/settlements","Settlements"]
 ].map(([label,k,href,action])=><tr key={k}><th scope="row">{label}</th><td>{fmt(k)}</td><td><Link href={href}>{action} <ArrowRight size={14}/></Link></td></tr>)}</tbody></table></div></section>
 <div className="sd-shortcuts"><Link href="/admin/inventory/products"><Boxes size={22}/><div><b>Product publication</b><small>Approved products and retail terms</small></div><ArrowRight size={17}/></Link><Link href="/admin/supply-work/briefs"><Factory size={22}/><div><b>Manufacturing briefs</b><small>Assign approved projects</small></div><ArrowRight size={17}/></Link><Link href="/admin/inventory"><Boxes size={22}/><div><b>Stock & warehouse</b><small>Review inventory and balances</small></div><ArrowRight size={17}/></Link><Link href="/admin/reports"><ChartColumn size={22}/><div><b>Commercial intelligence</b><small>Sales, cost and inventory reports</small></div><ArrowRight size={17}/></Link><Link href="/admin/accounts"><Inbox size={22}/><div><b>Account directory</b><small>Buyers and suppliers</small></div><ArrowRight size={17}/></Link><Link href="/admin/onboarding/invite"><Factory size={22}/><div><b>Invite supplier</b><small>Wholesale and production partners</small></div><ArrowRight size={17}/></Link></div>
 </main>;
}
