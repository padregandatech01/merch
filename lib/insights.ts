export type Month = { month: string; value: number | null; status?: string; revision?: number; through_time?: string };
export const historyStatus:Record<string,string>={verified:"Verified",verified_empty:"Verified empty",not_approved:"Awaiting approval",withdrawn:"Approval withdrawn",expired:"Approval expired",scheduled:"Approval scheduled",source_changed:"Source changed",withheld:"Privacy withheld",invalid:"Invalid source",missing:"Source unavailable",duplicate:"Inconsistent history"};
export function closedMonths(now = new Date(), count = 6) {
 const manila = new Date(now.getTime() + 8 * 3600000);
 return Array.from({length: count}, (_, i) => new Date(Date.UTC(manila.getUTCFullYear(), manila.getUTCMonth() - count + i, 1)).toISOString().slice(0,10));
}
const monthStart = (s:string) => /^\d{4}-(0[1-9]|1[0-2])-01$/.test(s);
const adjacent = (a:string,b:string) => monthStart(a)&&monthStart(b)&&new Date(b+"T00:00:00Z").getTime()===Date.UTC(Number(a.slice(0,4)),Number(a.slice(5,7)),1);
const valid = (v: number | null): v is number => v !== null && Number.isSafeInteger(v) && v >= 0;
export function evaluate(history: Month[]) {
 const prev=history.at(-2),last=history.at(-1);
 const a=prev?.value??null,b=last?.value??null;
 const change = prev&&last&&adjacent(prev.month,last.month)&&valid(a)&&valid(b) ? { previous:a, latest:b, delta:b-a, percent:a===0?null:(b-a)/a*100 } : null;
 const values = history.map(h=>h.value);
 if(history.length!==6 || !values.every(valid) || !history.every((h,i)=>monthStart(h.month)&&(i===0||adjacent(history[i-1].month,h.month)))) return {change,forecast:null};
 const mean=(v:number[])=>v.reduce((s,n)=>s+n/v.length,0);
 const errors=values.slice(3).map((v,i)=>Math.abs(v-Math.round(mean(values.slice(i,i+3)))));
 const naive=values.slice(3).map((v,i)=>Math.abs(v-values[i+2]));
 const mae=mean(errors),naiveMae=mean(naive);
 return {change,forecast:{value:Math.round(mean(values.slice(-3))),mae,naiveMae,beatsNaive:mae<naiveMae}};
}
export function coveredHistory(months:string[], rows:unknown):Month[]{
 const data=Array.isArray(rows)?rows:[];
 return months.map(month=>{
  const matching=data.filter(r=>r&&typeof r==="object"&&r.month===month);
  const row=matching[0];
  if(matching.length!==1)return {month,value:null,status:matching.length?"duplicate":"missing"};
  const status=typeof row.status==="string"&&Object.hasOwn(historyStatus,row.status)?row.status:row.coverage==="withheld"?"withheld":"missing";
  const meta={month,revision:Number.isSafeInteger(row.revision)&&row.revision>0?row.revision:undefined,through_time:typeof row.through_time==="string"&&Number.isFinite(Date.parse(row.through_time))?row.through_time:undefined};
  if(row.coverage!=="verified")return {...meta,value:null,status:status==="verified"||status==="verified_empty"?"invalid":status};
  const n=typeof row.value==="number"?row.value:typeof row.value==="string"&&/^\d+$/.test(row.value)?Number(row.value):NaN;
  const consistent=(row.status===undefined||row.status==="verified"||row.status==="verified_empty"&&n===0)&&valid(n);
  return {...meta,value:consistent?n:null,status:consistent?(n===0?"verified_empty":"verified"):"invalid"};
 });
}

export function historyBars(history: Month[]) { const max=Math.max(1,...history.flatMap(h=>valid(h.value)?[h.value]:[]));return history.map(h=>({month:h.month,percent:valid(h.value)?h.value/max*100:null})); }
