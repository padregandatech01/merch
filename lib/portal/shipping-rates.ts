export type RateInput={id:string;postal:string;municipality:string;warehouse:string;carrier:string;provider:"xendit"|"paymongo";fee:number;units:number;from:string;until:string;carrierRef:string};
const uuid=(v:unknown):v is string=>typeof v==="string"&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(v);
function text(v:unknown,max:number){return typeof v==="string"&&v.trim().length>=1&&v.trim().length<=max?v.trim():null;}
function date(v:unknown){if(typeof v!=="string"||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(v))return null;const d=new Date(v+"+08:00");return Number.isFinite(+d)&&new Date(+d+28800000).toISOString().slice(0,16)===v?v+"+08:00":null;}
export function rateInput(raw:Record<string,unknown>):RateInput|null{
 const {id,postal,provider}=raw,municipality=text(raw.municipality,120),warehouse=text(raw.warehouse,160),carrier=text(raw.carrier,120),carrierRef=text(raw.carrierRef,240),from=date(raw.from),until=date(raw.until);
 const feeRaw=raw.fee,unitsRaw=raw.units;
 if(!uuid(id)||typeof postal!=="string"||!/^\d{4}$/.test(postal)||!municipality||!warehouse||!carrier||!carrierRef||!(provider==="xendit"||provider==="paymongo")||!from||!until||Date.parse(until)<=Date.parse(from)||typeof feeRaw!=="string"||!/^\d{1,7}(\.\d{1,2})?$/.test(feeRaw)||typeof unitsRaw!=="string"||!/^\d{1,6}$/.test(unitsRaw))return null;
 const [whole,part=""]=feeRaw.split("."),fee=Number(whole)*100+Number(part.padEnd(2,"0")),units=Number(unitsRaw);
 if(fee>100000000||units<1||units>100000)return null;
 return {id,postal,municipality,warehouse,carrier,provider,fee,units,from,until,carrierRef};
}
export function reviewInput(id:unknown,op:unknown,evidence:unknown){
 const ref=text(evidence,240);
 return uuid(id)&&(op==="approved"||op==="rejected"||op==="revoke")&&ref?{id,op,evidence:ref}:null;
}
export function shippingActions(row:{state:string;can_decide:boolean;can_revoke:boolean}){
 return [...(row.state==="pending"&&row.can_decide?["approved","rejected"]:[]),...(["active","scheduled"].includes(row.state)&&row.can_revoke?["revoke"]:[])];
}
