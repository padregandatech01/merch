import Link from "next/link";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import {decideRelease} from "./actions";

const feedback:Record<string,string>={
  approved:"Department release approved.",withdrawn:"Department release withdrawn.",
  changed:"The source figures or revision changed. Review the current version.",
  failed:"The decision could not be saved. Check the evidence references and expiry.",
  denied:"Your finance release mandate is no longer active."
};
export default async function FinanceRelease({searchParams}:{searchParams:Promise<Record<string,string|string[]|undefined>>}){
  await requireAdmin();
  const q=await searchParams;
  const last=new Date(Date.now()+8*3600000);
  last.setUTCDate(1);
  last.setUTCMonth(last.getUTCMonth()-1);
  const month=typeof q.month==="string" && /^\d{4}-(0[1-9]|1[0-2])$/.test(q.month)?q.month:last.toISOString().slice(0,7);
  const db=await createClient();
  const {data,error}=await db.rpc("finance_release_review",{p_month:month+"-01"});
  const packet=data?.packet,latest=data?.latest;
  const notice=typeof q.result==="string"?feedback[q.result]:"";
  return <main className="store-accounts"><Link href="/admin/reports">All reports</Link><h1>Monthly finance release</h1><p><Link href="/admin/finance-release/days">Reconcile daily sales</Link></p>
    {notice && <p role="status">{notice}</p>}
    {error ? <p role="alert">{error.code==="42501"?"An active finance release mandate is required.":"Release information is temporarily unavailable."}</p>:<>
      <form method="get"><label>Manila reporting month <input type="month" name="month" defaultValue={month} max={last.toISOString().slice(0,7)} required/></label> <button>Review month</button></form>
      {latest && <section><h2>Latest release</h2><p>Revision {latest.revision} · {latest.state} · Expires {latest.expires_at}</p>
        {latest.state!=="Withdrawn" && latest.state!=="Expired" && <form action={decideRelease}>
          <input type="hidden" name="action" value="withdraw"/><input type="hidden" name="month" value={month}/>
          <input type="hidden" name="revision" value={latest.revision}/><input type="hidden" name="digest" value={latest.digest}/>
          <button>Withdraw revision {latest.revision}</button></form>}</section>}
      {!packet ? <p>No reconciled release candidate is available for this month.</p> : <section>
        <h2>Review revision {packet.revision}</h2>
        <p>{packet.dataset} · {month} · Source cutoff {packet.through_time}</p>
        <p>{packet.coverage==="withheld"?"Rows withheld after disclosure checks.":packet.coverage==="no_data"?"No qualifying rows in the source. Verify complete period coverage before approving an empty release.":"Aggregate rows proposed for HQ release."}</p>
        <details><summary>Inspect exact packet and digest</summary><pre style={{whiteSpace:"pre-wrap",overflowWrap:"anywhere"}}>{JSON.stringify(packet,null,2)}</pre>
          <p style={{overflowWrap:"anywhere"}}>SHA-256 {data.digest}</p></details>
        <form action={decideRelease} style={{display:"grid",gap:"0.75rem",maxWidth:"36rem"}}>
          <input type="hidden" name="action" value="approve"/><input type="hidden" name="month" value={month}/>
          <input type="hidden" name="revision" value={packet.revision}/><input type="hidden" name="digest" value={data.digest}/>
          <input type="hidden" name="through" value={packet.through_time}/>
          <label>Verified reconciliation reference <input name="reconciliation" maxLength={300} required/></label>
          <label>Verified disclosure review reference <input name="disclosure" maxLength={300} required/></label>
          <label>Permission expires (Manila time) <input type="datetime-local" name="expires" required/></label>
          <button>Approve this packet for HQ transfer</button>
        </form></section>}
    </>}
  </main>;
}
