"use client";
import {csv} from "@/lib/export-csv";
export default function ExportCsv({filename,rows,label="Export CSV"}:{filename:string;rows:(string|number|null)[][];label?:string}){
 return <button type="button" disabled={rows.length<=1} onClick={()=>{const url=URL.createObjectURL(new Blob(["\uFEFF",csv(rows)],{type:"text/csv;charset=utf-8"}));const a=document.createElement("a");a.href=url;a.download=filename;a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);}}>{label}</button>;
}
