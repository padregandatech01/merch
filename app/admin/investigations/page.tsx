import Link from "next/link";
import {redirect} from "next/navigation";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import "./cases.css";
type Incoming={id:string;subject:string;revision:number;category:string|null;reason:string;decided_at:string;received_at:string;acknowledged_at:string|null;conclusion:string|null;findings:string|null;recorded_at:string|null};
const home="/admin/investigations";
const date=(s:string)=>new Date(s).toLocaleString("en-PH",{timeZone:"Asia/Manila"});
async function ack(f:FormData){"use server";await requireAdmin();const db=await createClient();const {error}=await db.rpc("department_ack_case",{p_id:String(f.get("id")??"")});redirect(home+"?result="+(error?"error":"saved"));}
async function record(f:FormData){"use server";await requireAdmin();const db=await createClient();const {error}=await db.rpc("department_record_case_result",{p_id:String(f.get("id")??""),p_conclusion:String(f.get("conclusion")??""),p_findings:String(f.get("findings")??"")});redirect(home+"?result="+(error?"error":"saved"));}
export default async function Page({searchParams}:{searchParams:Promise<{result?:string}>}){
 await requireAdmin();const q=await searchParams;const db=await createClient();const {data,error}=await db.rpc("department_incoming_cases");const rows=!error&&Array.isArray(data)?data as Incoming[]:null;
 return <main className="case-workspace"><nav><Link href="/admin/reports">Intelligence</Link> / Investigations</nav><h1>Investigations</h1>{q.result==="saved"&&<p role="status">Saved locally.</p>}{q.result==="error"&&<p role="alert">Could not save the current investigation.</p>}
 {!rows?<p role="alert">Investigations unavailable.</p>:!rows.length?<p>No assigned investigations.</p>:rows.map(c=><section key={c.id}><h2>{c.subject}</h2><p>Revision {c.revision} · {c.category??"Feasibility"}</p><p>{c.reason}</p><p>Received {date(c.received_at)}</p><p>Commitment: Not authorized</p>{!c.acknowledged_at?<form action={ack}><input type="hidden" name="id" value={c.id}/><button>Acknowledge</button></form>:<><p>Acknowledged {date(c.acknowledged_at)}</p>{c.conclusion?<><p>{c.conclusion.replaceAll("_"," ")}</p><p>{c.findings}</p>{c.recorded_at&&<p>{date(c.recorded_at)}</p>}</>:<form action={record} className="case-form"><input type="hidden" name="id" value={c.id}/><label>Conclusion<select name="conclusion" required defaultValue=""><option value="" disabled>Select conclusion</option><option value="feasible">Feasible</option><option value="not_feasible">Not feasible</option><option value="needs_information">Needs information</option></select></label><label>Findings<textarea name="findings" required maxLength={1000} rows={4}/></label><button>Record findings</button></form>}</>}</section>)}</main>;
}
