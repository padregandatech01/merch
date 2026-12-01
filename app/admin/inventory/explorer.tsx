"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useCallback, useEffect, useRef, useState, type ReactNode } from "react";
import { ChevronRight, SlidersHorizontal } from "lucide-react";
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

type Report = {data: Snapshot; selection: Selection};
const yesterday = () => new Date(Date.now()+8*3600000-86400000).toISOString().slice(0,10);

export default function Explorer(initial: Report) {
  const path = usePathname();
  const [report,setReport] = useState(initial);
  const [draft,setDraft] = useState(initial.selection);
  const [dateIssue,setDateIssue] = useState("");
  const [state,setState] = useState<"ready"|"pending"|"failed"|"denied">("ready");
  const [announcement,setAnnouncement] = useState("");
  const controller = useRef<AbortController | null>(null);
  const lastUrl = useRef("");
  const {data,selection} = report;
  const pending = state==="pending";

  const update = useCallback(async (url: string, mode: "push"|"replace"|"none") => {
    const target = new URL(url,window.location.origin);
    const request = new AbortController();
    controller.current?.abort();
    controller.current=request;
    lastUrl.current=target.pathname+target.search;
    setState("pending");
    try {
      const result = await fetch(target.pathname+"/data"+target.search,{signal:request.signal,cache:"no-store",credentials:"same-origin"});
      if(request.signal.aborted) return;
      if(result.status===401 || result.status===403 || result.redirected) {
        setState("denied");
        return;
      }
      if(!result.ok) throw new Error("Could not update");
      const next: Report = await result.json();
      if(request.signal.aborted) return;
      if(mode!=="none" && window.location.pathname+window.location.search!==lastUrl.current) {
        const method=mode==="push"?"pushState":"replaceState";
        window.history[method](null,"",lastUrl.current);
      }
      setAnnouncement("Results updated, "+(next.data.rows?.length ?? 0)+" reviewed stock records.");
      setReport(next); setDraft(next.selection); setDateIssue(""); setState("ready");
    } catch {
      if(!request.signal.aborted) setState("failed");
    }
  },[]);
  useEffect(()=>{
    const restore=()=>{ if(window.location.pathname===path) void update(window.location.href,"none"); };
    window.addEventListener("popstate",restore);
    return ()=>{window.removeEventListener("popstate",restore);controller.current?.abort();};
  },[path,update]);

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
    void update(url,"push");
  }
  function link(change: Partial<Selection>, child: ReactNode, name?: string) {
    const url=href(change);
    return <Link href={url} aria-label={name} scroll={false} prefetch={false}
      onNavigate={event=>{ event.preventDefault(); navigate(url); }}>{child}</Link>;
  }
  function filter(change: Partial<Selection>) {
    const next={...draft,rowPage:1,colPage:1,...change};
    setDraft(next);
    if(next.day && next.day>yesterday()) {
      controller.current?.abort(); setState("ready"); setAnnouncement("");
      setDateIssue("Choose a completed day in Philippine time."); return;
    }
    setDateIssue("");
    void update(href(next),"replace");
  }
  if(state==="denied") return <p role="alert">Access to this report has ended. <Link href="/login">Sign in</Link></p>;
  return <div className={styles.explorer}>
    <p className={pending ? styles.live : "sr-only"} role="status" aria-live="polite">{pending ? "Updating results. Showing previous results." : announcement}</p>
    {state==="failed" && <div role="alert" className={styles.retry}>The update failed. Previous results are shown.
      <button onClick={()=>void update(lastUrl.current,"replace")}>Retry</button></div>}
    <section className={styles.answer} aria-labelledby="stock-question" aria-busy={pending}>
      <div><p className={styles.scope}>{date ? "Closing balance · "+date+" PHT" : "Closing balance · Philippine time"}</p>
        <h2 id="stock-question">{questions[measure][0]}</h2>
        <p>{sku || "All products"} <span aria-hidden="true">/</span> {warehouse || "All warehouses"}</p></div>
      <div className={styles.amount}><strong>{complete ? balance(total,measure) : "Unavailable"}</strong>
        <span>{complete ? (measure==="value" ? "Across reviewed stock records" : "Units across reviewed stock records") :
          cells.length ? "Some selected records lack a verified valuation." : "Awaiting a reviewed closing balance."}</span></div>
    </section>
    {(selection.day || sku || warehouse) && <nav className={styles.chips} aria-label="Active filters">
      {selection.day && link({day:""},"Day · "+selection.day+" ×","Remove closing day filter")}
      {sku && link({sku:""},"Product · "+sku+" ×","Remove product filter")}
      {warehouse && link({warehouse:""},"Warehouse · "+warehouse+" ×","Remove warehouse filter")}
    </nav>}
    <details className={styles.filters}><summary><SlidersHorizontal aria-hidden="true"/>Change question or filters</summary>
      <div className={styles.controls}>
        <label>Question<select name="measure" value={draft.measure} onChange={e=>filter({measure:e.target.value as Measure})}>{Object.entries(questions).map(([k,v])=><option key={k} value={k}>{v[0]}</option>)}</select></label>
        <label>Closing day<input type="date" name="day" max={yesterday()} value={draft.day} aria-invalid={!!dateIssue} aria-describedby={dateIssue ? "stock-date-error" : undefined}
          onChange={e=>filter({day:e.target.value})}/>{dateIssue && <span id="stock-date-error" role="alert">{dateIssue}</span>}</label>
        <label>Product<select name="sku" value={draft.sku} onChange={e=>filter({sku:e.target.value})}><option value="">All products</option>{options(data.skus,draft.sku).map(k=><option key={k}>{k}</option>)}</select></label>
        <label>Warehouse<select name="warehouse" value={draft.warehouse} onChange={e=>filter({warehouse:e.target.value})}><option value="">All warehouses</option>{options(data.warehouses,draft.warehouse).map(k=><option key={k}>{k}</option>)}</select></label>
      </div>
      {(draft.day || draft.sku || draft.warehouse || draft.measure!=="available" || draft.rows!=="sku") &&
        <button className={styles.clear} onClick={()=>{setDateIssue(""); void update(path,"replace");}}>Reset filters</button>}
    </details>
    <section className={styles.detail} aria-label="Stock breakdown" aria-busy={pending}>
      <div className={styles.bar}><div><h2>{questions[measure][1]}</h2><p>{labels[rows]} by {labels[column].toLowerCase()}</p></div>
        {link({rows:column},<>Browse by {labels[column].toLowerCase()}</>)}</div>
      {(sku || warehouse) && <nav className={styles.trail} aria-label="Drill selection">
        {link({sku:"",warehouse:""},"All stock")}
        {sku && <><ChevronRight aria-hidden="true"/>{link({warehouse:""},sku, "Show "+sku+" at all warehouses")}</>}
        {warehouse && <><ChevronRight aria-hidden="true"/>{link({sku:""},warehouse,"Show all products at "+warehouse)}</>}
      </nav>}
      {cells.length===0 ? <div className={styles.empty}><strong>No reviewed stock records</strong><p>{selection.day || sku || warehouse
        ? "Try another closing day, product or warehouse." : "A reconciled warehouse close will appear here once it is recorded."}</p></div> :
        <><div className={styles.stockList}>
          {shownRows.map(group=><article key={group}>
            <h3>{link({[rows]:group,rows:column},group,"Explore "+labels[rows].toLowerCase()+" "+group)}</h3>
            <details open={shownRows.length===1 || undefined}>
              <summary>Stock by {labels[column].toLowerCase()}</summary>
              <dl>{shownColumns.flatMap(item=>{
                const entry=matrix.get(group)?.get(item);
                return entry ? [<div key={item}>
                  <dt>{link({[rows]:group,[column]:item},item)}</dt>
                  <dd>{entry[measure]==null ? "Unavailable" : balance(BigInt(entry[measure]),measure)}</dd>
                </div>] : [];
              })}</dl>
            </details>
          </article>)}
          </div><details className={styles.sheet}><summary>Open comparison table</summary>
          <div className={styles.scroll} tabIndex={0} role="region" aria-label="Stock matrix, scroll for all columns"><table>
          <caption>{questions[measure][1]}{date ? " · "+date : ""}</caption>
          <thead><tr><th scope="col">{labels[rows]}</th>{shownColumns.map(c=><th key={c} scope="col">
            {link({[column]:c},c,"Focus "+labels[column].toLowerCase()+" "+c)}</th>)}</tr></thead>
          <tbody>{shownRows.map(r=><tr key={r}><th scope="row">{link({[rows]:r},r,"Focus "+labels[rows].toLowerCase()+" "+r)}</th>
            {shownColumns.map(c=>{const value=matrix.get(r)?.get(c)?.[measure];return <td key={c}>{value==null ? "Unavailable" : balance(BigInt(value),measure)}</td>;})}
          </tr>)}</tbody></table></div></details>
          {rowPages>1 && <nav className={styles.pages} aria-label="Result rows">{rowPage>1 && link({rowPage:rowPage-1,colPage},"Previous rows")}
            <span>Rows page {rowPage} of {rowPages}</span>{rowPage<rowPages && link({rowPage:rowPage+1,colPage},"Next rows")}</nav>}
          {colPages>1 && <nav className={styles.pages} aria-label="Result columns">{colPage>1 && link({colPage:colPage-1,rowPage},"Previous columns")}
            <span>Columns page {colPage} of {colPages}</span>{colPage<colPages && link({colPage:colPage+1,rowPage},"Next columns")}</nav>}</>}
    </section>
  </div>;
}
