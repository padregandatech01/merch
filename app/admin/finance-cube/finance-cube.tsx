import Form from "next/form";
import Link from "next/link";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import {closedMonths} from "@/lib/insights";
import {cube,config,states,value,group,contributors,formatAmount,type Dept} from "@/lib/finance-cube";
import "./finance-cube.css";
const route="/admin/finance-cube";
type Query=Record<string,string|undefined>;
export default async function FinanceCube({dept,query:q}:{dept:Dept;query:Query}){
 await requireAdmin();
 const db=await createClient(),months=closedMonths(),{data,error}=await db.rpc(dept+"_bi_finance_cube");
 const source=cube(error?null:data,months,dept),cfg=config[dept];
 const metric=q.metric&&Object.hasOwn(cfg.metrics,q.metric)?q.metric:Object.keys(cfg.metrics)[0];
 const metrics=cfg.metrics as Record<string,string>;
 const from=months.includes(q.from??"")?q.from!:months[0],to=months.includes(q.to??"")?q.to!:months.at(-1)!;
 const member=q.member&&source.members.has(q.member)?q.member:"",format=dept==="manga"&&["print","digital"].includes(q.format??"")?q.format!:"";
 const level=q.level==="year"||q.level==="quarter"?q.level:"month",pivot=q.pivot==="yes";
 const selected=months.filter(m=>m>=from&&m<=to),groups=new Map<string,string[]>();
 for(const m of selected){const k=group(m,level);groups.set(k,[...(groups.get(k)??[]),m]);}
 const members=(member?[member]:[...source.members.keys()]).sort((a,b)=>(source.members.get(a)??a).localeCompare(source.members.get(b)??b)||a.localeCompare(b));
 const page=Math.min(Math.max(1,Math.ceil(members.length/25)),Math.max(1,Number.isSafeInteger(Number(q.page))?Number(q.page):1)),shown=members.slice((page-1)*25,page*25);
 const params={metric,from,to,member,format,level,pivot:pivot?"yes":"no"};
 const href=(changes:Record<string,string>)=>route+"?"+new URLSearchParams({...params,...changes});
 const cell=(m:string[],id="")=>value(source,dept,m,metric,id||member,format);
 const timeHead=(k:string,days:string[])=>level==="month"?k:<Link href={href({level:level==="year"?"quarter":"month",from:days[0],to:days.at(-1)!})}>{k} ↗</Link>;
 const change=contributors(source,dept,selected,metric,member,format);
 const signed=(n:bigint)=>(n>BigInt(0)?"+":"")+formatAmount(n,metric);
 const memberHead=(id:string)=><Link href={href({member:id})}>{source.members.get(id)??id}</Link>;
 return <main className={"finance-cube "+dept}><header><p className="fc-kicker">APPROVED FINANCIAL EVIDENCE</p><h1>{dept==="manga"?"Edition sales analysis":dept==="anime"?"Subscription revenue analysis":"Merchandise sales analysis"}</h1><p>Six closed Manila months · same release evidence used for HQ reporting.</p><p><Link href={dept==="manga"?"/admin/intelligence":"/admin/reports"}>Back to intelligence</Link> · <Link href="/admin/reporting">Reporting periods</Link></p></header>
 {error&&<p role="alert">The report service is unavailable.</p>}
 <section className="fc-total" aria-label="Selected total"><small>{metrics[metric]}</small><strong>{selected.length?cell(selected):"Unavailable"}</strong><span>{from.slice(0,7)} – {to.slice(0,7)}{metric==="month_end_active"?" · closing month only":""}</span></section>
 <details className="fc-filters" open><summary>Filter and compare</summary><Form action={route} scroll={false}>
 <label>Measure<select name="metric" defaultValue={metric}>{Object.entries(metrics).map(([k,v])=><option key={k} value={k}>{v}</option>)}</select></label>
 <label>From<select name="from" defaultValue={from}>{months.map(m=><option key={m} value={m}>{m.slice(0,7)}</option>)}</select></label>
 <label>Through<select name="to" defaultValue={to}>{months.map(m=><option key={m} value={m}>{m.slice(0,7)}</option>)}</select></label>
 <label>{cfg.member}<select name="member" defaultValue={member}><option value="">All</option>{[...source.members].sort((a,b)=>a[1].localeCompare(b[1])).map(([id,label])=><option key={id} value={id}>{label}</option>)}</select></label>
 {dept==="manga"&&<label>Format<select name="format" defaultValue={format}><option value="">All formats</option><option value="digital">Digital</option><option value="print">Print</option></select></label>}
 <label>Group by<select name="level" defaultValue={level}><option value="month">Month</option><option value="quarter">Quarter</option><option value="year">Year</option></select></label>
 <input type="hidden" name="pivot" value={pivot?"yes":"no"}/><button type="submit">Apply</button><Link href={route}>Reset</Link></Form></details>
 <nav className="fc-tools" aria-label="Analysis controls"><Link href={href({pivot:pivot?"no":"yes"})}>Pivot axes</Link>{level!=="year"&&<Link href={href({level:level==="month"?"quarter":"year"})}>Roll up</Link>}{level!=="month"&&<Link href={href({level:level==="year"?"quarter":"month"})}>Drill down</Link>}{member&&<Link href={href({member:""})}>All {cfg.member.toLowerCase()}s</Link>}</nav>
 {!selected.length?<p role="alert">Choose an end month on or after the start month.</p>:<>
 <div className="fc-table" role="region" aria-label="Finance comparison table" tabIndex={0}><table><caption>{metrics[metric]} · {level} comparison</caption>
 {!pivot?<><thead><tr><th scope="col">{cfg.member}</th>{[...groups].map(([k,d])=><th key={k} scope="col">{timeHead(k,d)}</th>)}<th scope="col">Selected total</th></tr></thead><tbody>{shown.map(id=><tr key={id}><th scope="row">{memberHead(id)}</th>{[...groups].map(([k,d])=><td key={k}>{cell(d,id)}</td>)}<td>{cell(selected,id)}</td></tr>)}</tbody><tfoot><tr><th scope="row">All selected</th>{[...groups].map(([k,d])=><td key={k}>{cell(d)}</td>)}<td>{cell(selected)}</td></tr></tfoot></>:<><thead><tr><th scope="col">Period</th>{shown.map(id=><th key={id} scope="col">{memberHead(id)}</th>)}<th scope="col">All selected</th></tr></thead><tbody>{[...groups].map(([k,d])=><tr key={k}><th scope="row">{timeHead(k,d)}</th>{shown.map(id=><td key={id}>{cell(d,id)}</td>)}<td>{cell(d)}</td></tr>)}</tbody><tfoot><tr><th scope="row">Selected total</th>{shown.map(id=><td key={id}>{cell(selected,id)}</td>)}<td>{cell(selected)}</td></tr></tfoot></>}
 </table></div>{!shown.length&&<p role="status">No approved members in this history. See publication coverage below.</p>}{members.length>25&&<nav className="fc-tools" aria-label="Member pages">{page>1&&<Link href={href({page:String(page-1)})}>Previous</Link>}<span>{page} / {Math.ceil(members.length/25)} · totals include all selected members</span>{page*25<members.length&&<Link href={href({page:String(page+1)})}>Next</Link>}</nav>}
 </>}
 <section className="fc-coverage" aria-labelledby="contributor-heading"><h2 id="contributor-heading">Change contributors</h2>
 {metric==="month_end_active"?<p>Closing account balances are not decomposed as additive movements.</p>:!change?<p role="status">Select two consecutive approved months with complete values.</p>:<><p>{change.previous.slice(0,7)} → {change.current.slice(0,7)} · Net change <strong>{signed(change.total)}</strong></p>
 {change.top.length?<div className="fc-table" role="region" aria-label="Largest changes" tabIndex={0}><table><caption>Largest absolute changes in the selected scope</caption><thead><tr><th scope="col">{cfg.member}</th><th scope="col">Previous</th><th scope="col">Latest</th><th scope="col">Change</th></tr></thead><tbody>{change.top.map(r=><tr key={r.id}><th scope="row"><Link scroll={false} href={href({member:r.id,from:change.previous,to:change.current,level:"month"})}>{source.members.get(r.id)??r.id}</Link></th><td>{formatAmount(r.before,metric)}</td><td>{formatAmount(r.after,metric)}</td><td>{signed(r.delta)}</td></tr>)}{change.otherCount>0&&<tr><th scope="row">Other changes ({change.otherCount})</th><td>—</td><td>—</td><td>{signed(change.other)}</td></tr>}</tbody><tfoot><tr><th scope="row">Net change</th><td>{formatAmount(change.before,metric)}</td><td>{formatAmount(change.after,metric)}</td><td>{signed(change.total)}</td></tr></tfoot></table></div>:<p>No member-level changes in the approved periods.</p>}<p>These contributions explain the arithmetic change, not its cause.</p></>}</section>
 <details className="fc-coverage"><summary>Publication coverage and source evidence</summary><dl>{months.map(m=>{const p=source.index.get(m);return <div key={m}><dt>{m.slice(0,7)}</dt><dd>{states[p?.status??"missing"]??"Unavailable"}{p?.revision?" · Rev "+p.revision:""}{p?.through_time?" · Through "+p.through_time:""}</dd></div>})}</dl><p>{dept==="manga"?"Earned sales, credits and cash refunds are separate measures, using original purchase terms.":dept==="anime"?"Earned service revenue is separate from cash received; active accounts use the last selected month.":"Net sales, matched cost and gross profit use delivered goods, credits and cost reversals. Missing cost makes profit unavailable."} Missing or withheld periods are not zero. Current catalog labels are descriptive only; member identifiers preserve the released grain.</p></details></main>;
}
