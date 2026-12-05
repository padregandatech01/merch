import Link from "next/link";
import {requireAdmin} from "@/lib/auth/authorization";
import {createAdminClient} from "@/lib/supabase/admin";
import {assignBrief} from "./actions";
import "@/app/components/commercial.css";
type Brief={id:string;title:string;revision:number;scope:string;starts_at:string;expires_at:string;assigned:number};
type Supplier={id:string;name:string};
const date=(v:string)=>new Intl.DateTimeFormat("en-PH",{dateStyle:"medium",timeStyle:"short",timeZone:"Asia/Manila"}).format(new Date(v))+" PHT";
export default async function Page({searchParams}:{searchParams:Promise<{result?:string}>}){
 const staff=await requireAdmin(),q=await searchParams,r=await createAdminClient()?.rpc("department_brief_assignments",{p_staff:staff.id});
 const w:{briefs:Brief[];suppliers:Supplier[]}|null=r&&!r.error&&Array.isArray(r.data?.briefs)&&Array.isArray(r.data?.suppliers)?r.data:null;
 return <main className="commercial"><nav><Link href="/admin/supply-work">Supply submissions</Link> / Manufacturing briefs</nav><h1>Manufacturing briefs</h1><p>Invite qualified manufacturers to respond to an existing approved project brief. Sample and bulk contracts remain separate decisions.</p>
 {q.result&&<p role={q.result==="saved"?"status":"alert"}>{q.result==="saved"?"Assignment recorded. The manufacturer can open the invitation.":"Assignment unavailable. Check the brief and qualification."}</p>}
 {!w?<p role="alert">Brief assignments unavailable.</p>:!w.briefs.length?<p>No current approved briefs assigned to you.</p>:w.briefs.map(b=><section key={b.id}><h2>{b.title} · r{b.revision}</h2><p>{date(b.starts_at)} – {date(b.expires_at)}</p><p className="commercial-scope">{b.scope}</p><p>{b.assigned} active assignments</p>
 {!w.suppliers.length?<p>No qualified manufacturers.</p>:<form action={assignBrief}><input type="hidden" name="approval" value={b.id}/><label>Qualified manufacturer<select name="qualification" required defaultValue=""><option value="" disabled>Choose manufacturer</option>{w.suppliers.map(s=><option value={s.id} key={s.id}>{s.name}</option>)}</select></label><label className="commercial-check"><input type="checkbox" name="confirmed" value="yes" required/>Confirm invitation to the exact approved brief. This is not spending approval.</label><button>Assign brief</button></form>}</section>)}</main>;
}
