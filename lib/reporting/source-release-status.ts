export type SourceRelease={dataset:string;period:string;coverage:string|null;revision:number|null;through_time:string|null};
export function sourceStatus(row:SourceRelease|undefined){
 if(!row)return "Unavailable";
 if(!Number.isSafeInteger(row.revision)||Number(row.revision)<=0||!row.through_time||!Number.isFinite(Date.parse(row.through_time)))return "No verified source approval";
 if(row.coverage==="released")return "Approved for transfer";
 if(row.coverage==="no_data")return "Approved · verified empty";
 if(row.coverage==="withheld")return "Approved · figures withheld";
 return "Unavailable";
}
export function sourceRows(raw:unknown,expected:string[]):SourceRelease[]|null{
 if(!Array.isArray(raw)||raw.length!==expected.length)return null;
 const result:SourceRelease[]=[];
 for(const v of raw){
 if(!v||typeof v!=="object"||typeof v.dataset!=="string"||!expected.includes(v.dataset)||result.some(x=>x.dataset===v.dataset)||typeof v.period!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(v.period))return null;
 if(![null,"released","no_data","withheld"].includes(v.coverage))return null;
 if(v.coverage!==null&&(!Number.isSafeInteger(v.revision)||v.revision<=0||typeof v.through_time!=="string"||!Number.isFinite(Date.parse(v.through_time))))return null;
 result.push(v as SourceRelease);
 }return result;
}
