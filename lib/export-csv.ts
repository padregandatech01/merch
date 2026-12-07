export function csvCell(v:string|number|null|undefined):string {
 if(v===null||v===undefined)return "";
 let s=String(v);
 if(typeof v==="string"&&/^[\s\u0000-\u001f]*[=+\-@]/.test(s))s="'"+s;
 return '"'+s.replace(/"/g,'""')+'"';
}
export function csv(rows:(string|number|null|undefined)[][]){return rows.map(r=>r.map(csvCell).join(",")).join("\r\n")+"\r\n";}
