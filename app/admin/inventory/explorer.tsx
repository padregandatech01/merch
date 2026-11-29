"use client";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useTransition, type FormEvent, type ReactNode } from "react";
import { ArrowLeftRight, ChevronRight, SlidersHorizontal } from "lucide-react";
import styles from "./stock.module.css";

import { questions, stockMatrix, type Axis, type Measure, type Snapshot, type Selection } from "@/lib/admin/stock-matrix";
const labels = {sku:"Product", warehouse:"Warehouse"};
const amount = new Intl.NumberFormat("en-PH");
const dateFormat = new Intl.DateTimeFormat("en-PH", {dateStyle:"long",timeZone:"UTC"});

function balance(value: bigint, measure: Measure) {
  if (measure !== "value") return amount.format(value);
  return "₱" + amount.format(value / BigInt(100)) + "." + String(value % BigInt(100)).padStart(2,"0");
}
function options(items: string[] | null, selected: string) {
  return [...new Set([...(items ?? []),...(selected ? [selected] : [])])].sort();
}

export default function Explorer({ data, selection }: {data: Snapshot; selection: Selection}) {
  const path = usePathname();
  const router = useRouter();
  const [pending,start] = useTransition();
  const { sku,warehouse,measure,rows } = selection;
  const column: Axis = rows === "sku" ? "warehouse" : "sku";
  const cells = data.rows ?? [];
  const {matrix,total,complete,rowKeys,columnKeys} = stockMatrix(cells,measure,rows);
  const rowPages = Math.max(1, Math.ceil(rowKeys.length/20));
  const colPages = Math.max(1, Math.ceil(columnKeys.length/6));
  const rowPage = Math.min(selection.rowPage,rowPages), colPage = Math.min(selection.colPage,colPages);
  const shownRows = rowKeys.slice((rowPage-1)*20,rowPage*20);
  const shownColumns = columnKeys.slice((colPage-1)*6,colPage*6);
  const date = data.day ? dateFormat.format(new Date(data.day+"T12:00:00Z")) : null;

  function href(change: Partial<Selection>) {
    const next = {...selection,day: data.day ?? selection.day,rowPage:1,colPage:1,...change};
    const query = new URLSearchParams();
    for (const [key,value] of Object.entries(next)) {
      if (value && !((key==="rowPage" || key==="colPage") && value===1)) query.set(key,String(value));
    }
    return path+"?"+query;
  }
  function navigate(url: string) {
    start(()=>router.push(url,{scroll:false}));
  }
  function link(change: Partial<Selection>, child: ReactNode, name?: string) {
    const url=href(change);
    return <Link href={url} aria-label={name} scroll={false} prefetch={false}
      onNavigate={event=>{ event.preventDefault(); navigate(url); }}>{child}</Link>;
  }
  function apply(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const inputs = new FormData(event.currentTarget);
    const query = new URLSearchParams();
    for(const [key,value] of inputs) if(typeof value === "string" && value) query.set(key,value);
    navigate(path+"?"+query);
  }

  return <div className={styles.explorer}>
    <p className={styles.live} role="status" aria-live="polite">{pending ? "Updating stock report…" : ""}</p>
    <section className={styles.answer} aria-labelledby="stock-question" aria-busy={pending}>
      <div><p className={styles.scope}>{date ? "Closing balance · "+date+" PHT" : "Closing balance · Philippine time"}</p>
        <h2 id="stock-question">{questions[measure][0]}</h2>
        <p>{sku || "All products"} <span aria-hidden="true">/</span> {warehouse || "All warehouses"}</p></div>
      <div className={styles.amount}><strong>{complete ? balance(total,measure) : "Unavailable"}</strong>
        <span>{complete ? (measure==="value" ? "Across reviewed stock records" : "Units across reviewed stock records") :
          cells.length ? "Some selected records lack a verified valuation." : "Awaiting a reviewed closing balance."}</span></div>
    </section>
    <details className={styles.filters}><summary><SlidersHorizontal aria-hidden="true"/>Change question or filters</summary>
      <form key={JSON.stringify(selection)} action={path} onSubmit={apply}>
        <label>Question<select name="measure" defaultValue={measure}>{Object.entries(questions).map(([k,v])=><option key={k} value={k}>{v[0]}</option>)}</select></label>
        <label>Closing day<input type="date" name="day" defaultValue={selection.day || data.day || ""}/></label>
        <label>Product<select name="sku" defaultValue={sku}><option value="">All products</option>{options(data.skus,sku).map(k=><option key={k}>{k}</option>)}</select></label>
        <label>Warehouse<select name="warehouse" defaultValue={warehouse}><option value="">All warehouses</option>{options(data.warehouses,warehouse).map(k=><option key={k}>{k}</option>)}</select></label>
        <input type="hidden" name="rows" value={rows}/>
        <div className={styles.formActions}><button disabled={pending}>Apply</button><Link href={path}>Reset</Link></div>
      </form>
    </details>
    <section className={styles.detail} aria-label="Stock breakdown" aria-busy={pending}>
      <div className={styles.bar}><div><h2>{questions[measure][1]}</h2><p>{labels[rows]} by {labels[column].toLowerCase()}</p></div>
        {link({rows:column},<><ArrowLeftRight aria-hidden="true"/>Swap axes</>)}</div>
      {(sku || warehouse) && <nav className={styles.trail} aria-label="Drill selection">
        {link({sku:"",warehouse:""},"All stock")}
        {sku && <><ChevronRight aria-hidden="true"/>{link({warehouse:""},sku, "Show "+sku+" at all warehouses")}</>}
        {warehouse && <><ChevronRight aria-hidden="true"/>{link({sku:""},warehouse,"Show all products at "+warehouse)}</>}
      </nav>}
      {cells.length===0 ? <div className={styles.empty}><strong>No reviewed stock records</strong><p>{selection.day || sku || warehouse
        ? "Try another closing day, product or warehouse." : "A reconciled warehouse close will appear here once it is recorded."}</p></div> :
        <><div className={styles.scroll} tabIndex={0} role="region" aria-label="Stock matrix, scroll for all columns"><table>
          <caption>{questions[measure][1]}{date ? " · "+date : ""}</caption>
          <thead><tr><th scope="col">{labels[rows]}</th>{shownColumns.map(c=><th key={c} scope="col">
            {link({[column]:c},c,"Focus "+labels[column].toLowerCase()+" "+c)}</th>)}</tr></thead>
          <tbody>{shownRows.map(r=><tr key={r}><th scope="row">{link({[rows]:r},r,"Focus "+labels[rows].toLowerCase()+" "+r)}</th>
            {shownColumns.map(c=>{const value=matrix.get(r)?.get(c)?.[measure];return <td key={c}>{value==null ? "Unavailable" : balance(BigInt(value),measure)}</td>;})}
          </tr>)}</tbody></table></div>
          {rowPages>1 && <nav className={styles.pages} aria-label="Result rows">{rowPage>1 && link({rowPage:rowPage-1,colPage},"Previous rows")}
            <span>Rows page {rowPage} of {rowPages}</span>{rowPage<rowPages && link({rowPage:rowPage+1,colPage},"Next rows")}</nav>}
          {colPages>1 && <nav className={styles.pages} aria-label="Result columns">{colPage>1 && link({colPage:colPage-1,rowPage},"Previous columns")}
            <span>Columns page {colPage} of {colPages}</span>{colPage<colPages && link({colPage:colPage+1,rowPage},"Next columns")}</nav>}</>}
    </section>
  </div>;
}
