export function peso(value: string | bigint) {
  const amount = BigInt(value);
  const absolute = amount < 0 ? -amount : amount;
  return (amount < 0 ? "−₱" : "₱") + (absolute / BigInt(100)).toLocaleString("en-PH") + "." + (absolute % BigInt(100)).toString().padStart(2,"0");
}
export function validRange(first:string,last:string,today:string) {
  const day = (v:string) => /^\d{4}-\d{2}-\d{2}$/.test(v) && Number.isFinite(Date.parse(v)) && new Date(v).toISOString().slice(0,10) === v;
  return day(first) && day(last) && first <= last && last <= today && Date.parse(last)-Date.parse(first) <= 365*86400000;
}
