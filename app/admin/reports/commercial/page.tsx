import Link from "next/link";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import Filters from "./filters";
import {peso,validRange} from "./display";
import "./report.css";
export default async function CommercialReport({searchParams}:{searchParams:Promise<Record<string,string|string[]|undefined>>}) {
  await requireAdmin();
  const q=await searchParams;
  const today=new Date(Date.now()+8*3600000).toISOString().slice(0,10);
  const yesterday=new Date(Date.now()+8*3600000-86400000).toISOString().slice(0,10);
  const from=typeof q.from==="string"?q.from:yesterday;
  const subject=q.subject==="profit"?"profit":"buyers";
  const profit=subject==="profit",to=profit?from:typeof q.to==="string"?q.to:from;
  const valid=validRange(from,to,today);
  const db=await createClient();
  const {data,error}=valid?await db.rpc("merch_commercial_report",{p_subject:subject,p_from:from,p_to:to}):{data:null,error:null};
  return <main className="store-accounts"><Link href="/admin/reports">All reports</Link><h1>{profit?"Daily gross profit":"Highest-spending buyers"}</h1>
    <Filters today={today} initial={{from,to,edition:""}} subject={subject} single={profit}/>
    {error?<p role="alert">Financial evidence is unavailable. <a href="">Retry report</a></p>:!valid?null:data?.coverage!=="verified"?<p>Results are unavailable until every selected day is reconciled.</p>:profit?<>
      <h2>{data.original_cost===null||data.recovered_cost===null?"Gross profit unavailable":peso(BigInt(data.earned)-BigInt(data.credits)-BigInt(data.original_cost)+BigInt(data.recovered_cost))}</h2>
      <dl><dt>Delivered item sales</dt><dd>{peso(data.earned)}</dd><dt>Approved item credits</dt><dd>{peso(data.credits)}</dd>
      <dt>Original cost of delivered goods</dt><dd>{data.original_cost===null?"Unavailable":peso(data.original_cost)}</dd>
      <dt>Cost recovered from inspected returns</dt><dd>{data.recovered_cost===null?"Unavailable":peso(data.recovered_cost)}</dd></dl></>:
      data.buyers.length?<><h2>Highest net merchandise spend · {peso(data.buyers[0].spend)}</h2><ul>{data.buyers.map((b:{buyer:string;spend:string})=><li key={b.buyer}>Buyer {b.buyer}</li>)}</ul><p>Delivered item sales less approved credits effective in this range. All buyers tied for first appear.</p></>:<p>No buyer had positive net merchandise spend in this period.</p>}
  </main>;
}
