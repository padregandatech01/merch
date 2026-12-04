import Link from "next/link";
import { evaluate, historyStatus, type Month } from "@/lib/insights";
const fmt=(v:number)=>v.toLocaleString("en-PH",{maximumFractionDigits:1});
export default function InsightSeries({title,history,explore}:{title:string;history:Month[];explore:string}){
 const {change,forecast}=evaluate(history);
 return <section className="insight-series" aria-label={title}>
 <header><h2>{title}</h2><p>Six most recent closed Manila months. Unknown, withheld and unreconciled periods are unavailable, not zero.</p></header>
 <div className="insight-modes">
 <section><h3>Descriptive <small>What happened?</small></h3><dl>{history.map(h=><div key={h.month}><dt>{h.month.slice(0,7)}</dt><dd>{h.value===null?(historyStatus[h.status??"missing"]??"Unavailable"):fmt(h.value)}{h.value!==null&&h.status==="verified_empty"&&<small> · Verified empty</small>}{h.revision!==undefined&&<small> · Rev {h.revision}</small>}</dd></div>)}</dl></section>
 <section><h3>Diagnostic <small>What changed?</small></h3>{change?<><strong>{change.delta>0?"+":""}{fmt(change.delta)}</strong><p>{fmt(change.previous)} → {fmt(change.latest)} {change.percent===null?"(previous month was zero)":"("+fmt(change.percent)+"%)"}. This is a comparison, not proof of cause.</p></>:<p>Two consecutive verified months are required.</p>}<Link href={explore}>Investigate contributors in OLAP →</Link></section>
 <section><h3>Predictive <small>What may happen?</small></h3>{forecast?<><strong>{fmt(forecast.value)}</strong><p>Exploratory trailing-three-month baseline. Rolling MAE {fmt(forecast.mae)}; last-month baseline MAE {fmt(forecast.naiveMae)}. Three backtest observations, not a confidence interval. {forecast.beatsNaive?"Lower error on these observations; more history required.":"No demonstrated improvement over the last-month baseline."}</p></>:<p>Unavailable until six consecutive verified months are present.</p>}</section>
 <section><h3>Prescriptive <small>What should we do?</small></h3>{!forecast||!change?<p>Establish complete reconciled history before recommending commercial changes.</p>:!forecast.beatsNaive?<p>Investigate segment changes and collect more evidence; do not use this baseline for commitments.</p>:change.delta<0?<p>Investigate declining segments and check supply and availability before comparing interventions.</p>:<p>Review segment changes, rights, capacity and costs before changing supply or pricing.</p>}<p><small>Advisory review guidance only. No automated approval or spending.</small></p></section>
 </div></section>;
}
