import Form from "next/form";
import Link from "next/link";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import Pending from "@/app/components/feedback/submit-button";
import {closeDay} from "./actions";

const labels:Record<string,string>={sale:"Delivered sales",credit:"Sales credits",return:"Inspected returns",cash_refund:"Confirmed cash refunds"};
function peso(value:string) {
 const cents = BigInt(value);
 const negative = cents < BigInt(0);
 const absolute = negative ? -cents : cents;
 const whole = (absolute / BigInt(100)).toLocaleString("en-PH");
 const decimal = String(absolute % BigInt(100)).padStart(2,"0");
 return (negative ? "−" : "") + "₱" + whole + "." + decimal;
}
type Totals={kind:string;count:number;units:string;amount:string;cost?:string|null};
export default async function DailyReview({searchParams}:{searchParams:Promise<{day?:string;result?:string}>}) {
 await requireAdmin();
 const {day:requested,result}=await searchParams;
 const latest=new Date(Date.now()+8*3600000-86400000).toISOString().slice(0,10);
 const day=typeof requested==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(requested)?requested:latest;
 const db=await createClient();
 const {data,error}=await db.rpc("commercial_day_review",{p_day:day});
 const totals:Totals[]=Array.isArray(data?.totals)?data.totals:[];
 return <main className="sr-shell">
  <Link href="/admin/finance-release">Monthly finance release</Link>
  <header className="sr-top"><div><h1>Daily sales reconciliation</h1><p>Review a completed Manila day against the department’s records before closing it.</p></div></header>
  {result==="closed"&&<p role="status">Reconciliation recorded.</p>}
  {result==="failed"&&<p role="alert">The day could not be closed. Check the latest source totals and the evidence reference.</p>}
  {error?.code==="42501"?<p role="alert">An active finance release mandate is required.</p>:<>
   <Form action="/admin/finance-release/days" className="sr-filter"><label>Reporting day<input type="date" name="day" defaultValue={day} max={latest} required/></label><button>Review day</button></Form>
   {error?<p role="alert">Choose a valid completed Manila day.</p>:data&&<section className="sr-card">
    <h2>{day} · {data.state==="closed"?"Closed":data.state==="changed"?"Source changed":"Open"}</h2>
    {totals.length?<dl className="sr-facts">{totals.map(row=><div key={row.kind}><dt>{labels[row.kind]??row.kind}</dt>
      <dd>{row.count} records · {row.units} units · {peso(row.amount)}</dd>
      {Object.hasOwn(row,"cost")&&<dd>Matched cost {row.cost==null?"unavailable":peso(row.cost)}</dd>}
    </div>)}</dl>:<p>No events were recorded for this day. Confirm actual coverage before closing a zero day.</p>}
    {data.state==="closed"?<p>Revision {data.revision} matches the records shown.</p>:<form action={closeDay} className="sp-form">
      <input type="hidden" name="day" value={day}/><input type="hidden" name="digest" value={data.digest}/>
      <label>Verified reconciliation reference<input name="reference" maxLength={300} required/></label>
      <Pending pendingLabel="Recording…">Close reviewed day</Pending>
    </form>}
   </section>}
  </>}
 </main>;
}
