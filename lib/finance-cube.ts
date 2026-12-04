// Approved local finance cube. No transactional writes or inferred missing amounts.
export type Dept="manga"|"anime"|"merch";
export const config={
 manga:{id:"volume_id",member:"Volume",metrics:{units_delivered:"Delivered units",earned_sales_centavos:"Earned item sales",sales_credit_centavos:"Sales credits",cash_refund_centavos:"Confirmed cash refunds"}},
 anime:{id:"offer_id",member:"Plan",metrics:{paid_period_starts:"Paid periods started",month_end_active:"Active accounts at month end",recognized_plan_revenue_centavos:"Earned service revenue"}},
 merch:{id:"sku_id",member:"SKU",metrics:{sold_units:"Delivered units",returned_units:"Cost-reversed return units",recognized_net_sales_centavos:"Net item sales",matched_cogs_centavos:"Matched cost",gross_margin_centavos:"Gross profit"}}
} as const;
export const states:Record<string,string>={released:"Approved",no_data:"Verified empty",withheld:"Privacy withheld",not_approved:"Awaiting approval",withdrawn:"Withdrawn",expired:"Expired",scheduled:"Scheduled",source_changed:"Source changed",invalid:"Inconsistent publication",too_large:"Too many facts for this explorer",missing:"Unavailable"};
type Fact=Record<string,unknown>;
type Partition={status:string;revision:number|null;through_time:string|null;rows:Fact[]};
const validId=(s:unknown):s is string=>typeof s==="string"&&s.trim().length>0&&s.length<=160;
const integer=(v:unknown):bigint|null=>typeof v==="string"&&/^-?\d{1,40}$/.test(v)?BigInt(v):null;
export function cube(raw:unknown,months:string[],dept:Dept){
 const index=new Map<string,Partition>(),members=new Map<string,string>();
 const data=Array.isArray(raw)?raw:[];
 const key=config[dept].id;
 for(const month of months){
  const matches=data.filter(x=>x&&x.month===month);
  const p=matches[0];const invalid:Partition={status:matches.length?"invalid":"missing",revision:null,through_time:null,rows:[]};
  if(matches.length!==1||!p||!Object.hasOwn(states,p.status)||!Array.isArray(p.rows)){index.set(month,invalid);continue;}
  if(p.status!=="not_approved"&&(!Number.isSafeInteger(p.revision)||p.revision<1||typeof p.through_time!=="string"||!Number.isFinite(Date.parse(p.through_time)))){index.set(month,invalid);continue;}
  if(p.status!=="released"){
   index.set(month,p.rows.length?invalid:{status:p.status,revision:p.revision??null,through_time:p.through_time??null,rows:[]});continue;
  }
  const keys=new Set<string>();let ok=p.rows.length>0&&p.rows.length<=500;
  for(const r of p.rows){
   if(!r||typeof r!=="object"||!validId(r[key])||(dept==="manga"&&r.format!=="digital"&&r.format!=="print")){ok=false;break;}
   const grain=JSON.stringify([r[key],dept==="manga"?r.format:null]);
   if(keys.has(grain)){ok=false;break;}keys.add(grain);
  }
  if(!ok){index.set(month,invalid);continue;}
  index.set(month,{status:"released",revision:p.revision,through_time:p.through_time,rows:p.rows});
  for(const r of p.rows){const id=r[key] as string;members.set(id,validId(r.label)?r.label:id);}
 }
 return {index,members};
}
export function group(month:string,level:string){
 return level==="year"?month.slice(0,4):level==="quarter"?month.slice(0,4)+" Q"+Math.ceil(Number(month.slice(5,7))/3):month.slice(0,7);
}
export function value(source:ReturnType<typeof cube>,dept:Dept,months:string[],metric:string,member="",format=""){
 if(!months.length||new Set(months).size!==months.length||!Object.hasOwn(config[dept].metrics,metric)||(format&&!(dept==="manga"&&["digital","print"].includes(format)))||(member&&!source.members.has(member)))return "Unavailable";
 const selected=metric==="month_end_active"?[...months].sort().slice(-1):months;
 let sum=BigInt(0);
 for(const month of selected){
  const p=source.index.get(month);
  if(p?.status==="withheld")return "Withheld";
  if(!p||!["released","no_data"].includes(p.status))return "Unavailable";
  const rows=p.rows.filter(r=>(!member||r[config[dept].id]===member)&&(!format||r.format===format));
  if(metric==="month_end_active"&&p.status==="released"&&!rows.length)return "Unavailable";
  for(const r of rows){const n=integer(r[metric]);if(n===null||(n<BigInt(0)&&!["recognized_net_sales_centavos","matched_cogs_centavos","gross_margin_centavos"].includes(metric)))return "Unavailable";sum+=n;}
 }
 if(metric.endsWith("_centavos")){const a=sum<BigInt(0)?-sum:sum;return (sum<BigInt(0)?"−₱":"₱")+(a/BigInt(100)).toLocaleString("en-PH")+"."+(a%BigInt(100)).toString().padStart(2,"0");}
 return sum.toLocaleString("en-PH");
}
