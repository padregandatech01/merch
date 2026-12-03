export type Month = { month: string; value: number | null };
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
  if(matching.length!==1||row.coverage!=="verified")return {month,value:null};
  const n=typeof row.value==="number"?row.value:typeof row.value==="string"&&/^\d+$/.test(row.value)?Number(row.value):NaN;
  return {month,value:valid(n)?n:null};
 });
}
