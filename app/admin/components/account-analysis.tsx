import Link from "./account-report-link";
import styles from "./account-questions.module.css";
import AccountAnalysisForm from "./account-analysis-form";
import {accountLabels,customerType,departmentId,supplierTypes} from "@/lib/portal/config";
import {accountDetailUrl,accountGroups,adminRole,accountListFields,accountRoute,axes,buildAccountMatrix,inlineCubeUrl,parseCubeView,manilaMonth,periodDepth,timeDrillDown,timeDrillUp,timeLevels,type AccountCell,type Axis,type CubeView} from "@/lib/admin/account-cube-model";

const roles=[customerType,adminRole,...supplierTypes];
const roleLabel=(role:string)=>role===adminRole?"Department admin":accountLabels[role]??role;
const formatter=new Intl.NumberFormat("en-PH");
const months=new Intl.DateTimeFormat("en-PH",{month:"short",year:"numeric",timeZone:"UTC"});
const labelTime=(key:string)=>periodDepth(key)===3?months.format(new Date(key+"-01T00:00:00Z")):periodDepth(key)===2?key.slice(5)+" "+key.slice(0,4):key;
const accessLabels={active:"Not suspended",suspended:"Suspended",not_tracked:"Not tracked"};
function memberLabel(axis:Axis,key:string){
 if(axis==="time")return labelTime(key);
 if(axis==="status")return accessLabels[key as keyof typeof accessLabels]??key;
 return accountGroups.find(([value])=>value===key)?.[1]??roleLabel(key);
}

export default function AccountAnalysis({view,cells,listUrl,checkedAt}:{view:CubeView;cells:AccountCell[]|null;listUrl:string;checkedAt:string|null}){
 const cubeHref=(next:CubeView)=>inlineCubeUrl(next,listUrl);
 const rowLabelForView=(axis:Axis)=>axis==="account"?(view.accountLevel==="group"?"Account group":"Account type"):axis==="time"?"By "+view.timeLevel:"Access status";
 const matrix=cells?buildAccountMatrix(cells,view,roles,customerType):null;
 const year=Number(manilaMonth(new Date()).slice(0,4));
 const scopeYear=(view.period||view.focus).slice(0,4)||String(year);
 const quarters=Array.from({length:4},(_,i)=>scopeYear+"-Q"+(i+1));
 const scopeMonths=Array.from({length:12},(_,i)=>scopeYear+"-"+String(i+1).padStart(2,"0"));
 const otherYears=[...new Set([...(cells??[]).map(cell=>Number(cell.month.slice(0,4))),Number(scopeYear)])]
  .filter(value=>value!==year&&value!==year-1).sort((a,b)=>b-a);
 const hasTime=view.row==="time"||view.col==="time",down=timeDrillDown(view),up=timeDrillUp(view);
 const heading=(axis:Axis,key:string)=>{
  const label=memberLabel(axis,key),next=axis==="time"?timeDrillDown(view,key):null;
  return next?<Link className="sr-link" prefetch={false} href={cubeHref(next)} aria-label={"Drill into "+label}>{label} <span aria-hidden="true">▾</span></Link>:label;
 };
 const countCell=(count:number,row="",col="")=>{
  const detail=count>0?accountDetailUrl(view,row,col,roles,customerType):null;
  const label=[row&&memberLabel(view.row,row),col&&memberLabel(view.col,col),formatter.format(count)+" accounts"].filter(Boolean).join(", ");
  return detail?<Link className="sr-link" prefetch={false} href={inlineCubeUrl(view,detail,"account-records")} aria-label={label+". Open matching accounts."}>{formatter.format(count)}</Link>:formatter.format(count);
 };
 const rowLabel=rowLabelForView(view.row),colLabel=rowLabelForView(view.col);
 const scope=[
  accountGroups.find(([key])=>key===view.group)?.[1],
  view.period?labelTime(view.period):"All dates",
  view.status?accessLabels[view.status]:null,
  view.roles.length?view.roles.map(roleLabel).join(", "):null,
 ].filter(Boolean).join(" · ");
 return <section id="account-analysis" tabIndex={-1} className="sr-shell ac-inline" data-dept={departmentId} aria-labelledby="cube-heading">
  <div className="sr-card ac-panel">
   <nav className={styles.questions} aria-label="Account questions">
    <Link href={cubeHref({...parseCubeView({},roles),period:String(year),timeLevel:"month"})}>When were current accounts added this year?</Link>
    <Link href={cubeHref({...parseCubeView({},roles),status:"suspended",timeLevel:"year"})}>How many accounts are suspended?</Link>
    <Link href={cubeHref({...parseCubeView({},roles),group:"suppliers",accountLevel:"type",row:"account",col:"time"})}>Which supplier types have accounts?</Link>
   </nav>
   <div className="sr-section-heading"><div><h2 id="cube-heading">Account Analysis</h2>
    <p>{matrix?formatter.format(matrix.total)+" current account records":"Department account counts"}</p></div>
   </div>
   {!cells?<p className="sr-alert" role="alert">Account counts are unavailable. <a href={cubeHref(view)}>Retry account analysis</a>.</p>:<>
    <h3>Report filters</h3>
    <AccountAnalysisForm action={accountRoute+"#account-analysis"} className="ac-form" selection={{
      cubeFocus:view.focus, cubeGroup:view.group, cubePeriod:view.period, cubeStatus:view.status,
      timeLevel:view.timeLevel, cubeRoles:view.roles, accountLevel:view.accountLevel, row:view.row, col:view.col,
    }}>
     <input type="hidden" name="view" value="analysis"/>
     <input type="hidden" name="cubeFocus" value={view.focus}/>
     {Array.from(accountListFields(listUrl),([name,value])=><input key={name} type="hidden" name={name} value={value}/>)}
     <div className="ac-fields ac-direct-controls">
      <label>Account group<select name="cubeGroup" defaultValue={view.group}>
       {accountGroups.map(([key,label])=><option key={key} value={key}>{label}</option>)}
      </select></label>
      <label>Date range<select name="cubePeriod" defaultValue={view.period}>
       <option value="">All time</option><option value={year}>This year ({year})</option><option value={year-1}>Last year ({year-1})</option>
       {otherYears.length?<optgroup label="Other years">{otherYears.map(value=><option key={value} value={value}>{value}</option>)}</optgroup>:null}
       <optgroup label={scopeYear+" quarters"}>{quarters.map(value=><option key={value} value={value}>{labelTime(value)}</option>)}</optgroup>
       <optgroup label={scopeYear+" months"}>{scopeMonths.map(value=><option key={value} value={value}>{labelTime(value)}</option>)}</optgroup>
      </select></label>
      <label>Access status<select name="cubeStatus" defaultValue={view.status}>
       <option value="">All statuses</option>
       <option value="active">Not suspended</option>
       <option value="suspended">Suspended</option>
       <option value="not_tracked">Not tracked (staff)</option>
      </select></label>
      <label>Group dates by<select name="timeLevel" defaultValue={view.timeLevel}>
       {timeLevels.map(([key,label])=><option key={key} value={key}>{label}</option>)}
      </select></label>
     </div>
     <details className="ac-filter-panel">
      <summary>Filter by specific account types</summary>
      <fieldset className="ac-extra-controls">
       <legend>Account types</legend>
       <div className="ac-types">
        {roles.map(role=><label key={role}>
         <input type="checkbox" name="cubeRoles" value={role} defaultChecked={view.roles.includes(role)}/>{roleLabel(role)}
        </label>)}
       </div>
       <p className="sr-note">Selected types must match the account group. Leave unchecked to include all types in that group.</p>
      </fieldset>
     </details>
     <details className="ac-filter-panel">
      <summary>Table layout</summary>
      <div className="ac-fields ac-extra-controls">
       <label>Account breakdown<select name="accountLevel" defaultValue={view.accountLevel}>
        <option value="group">By account group</option><option value="type">By specific account type</option>
       </select></label>
       <label>Rows<select name="row" defaultValue={view.row}>
        {axes.map(([key,label])=><option key={key} value={key}>{label}</option>)}
       </select></label>
       <label>Columns<select name="col" defaultValue={view.col}>
        {axes.map(([key,label])=><option key={key} value={key}>{label}</option>)}
       </select></label>
      </div>
     </details>
    </AccountAnalysisForm>
    <p className="sr-note"><strong>Results for</strong> · {scope}{view.focus?" · Drilled into "+labelTime(view.focus):""}</p>
    <nav className="ac-drills ac-time-nav" aria-label="Account analysis controls">
     {hasTime?<span>By {view.timeLevel}</span>:null}
     {hasTime&&up&&view.timeLevel!=="year"?<Link className="ac-control" prefetch={false} href={cubeHref(up)}>↑ Drill up to {up.timeLevel==="year"?"years":"quarters"}</Link>:null}
     {hasTime&&down?<Link className="ac-control" prefetch={false} href={cubeHref(down)}>↓ Drill down to {down.timeLevel==="quarter"?"quarters":"months"}</Link>:null}
     {view.focus?<Link className="sr-link" prefetch={false} href={cubeHref({...view,focus:""})}>Clear drill focus</Link>:null}
     <Link className="ac-control" prefetch={false} href={cubeHref({...view,row:view.col,col:view.row})}>Browse by {colLabel.toLowerCase()}</Link>
     <Link className="sr-link" prefetch={false} href={cubeHref(parseCubeView({},roles))}>Reset report</Link>
    </nav>
    {matrix&&matrix.rows.length&&matrix.columns.length?<>
    <div className="account-breakdown" aria-label={"Browse by "+rowLabel.toLowerCase()}>
     {matrix.rows.map(row=><article key={row}>
      <header><h3>{heading(view.row,row)}</h3><strong>{countCell(matrix.rowTotals.get(row)??0,row)}</strong></header>
      <details><summary>Breakdown by {colLabel.toLowerCase()}</summary><dl>
       {matrix.columns.map(col=><div key={col}><dt>{heading(view.col,col)}</dt><dd>{countCell(matrix.counts.get(row)?.get(col)??0,row,col)}</dd></div>)}
      </dl></details>
     </article>)}
     <p>Selection total · {countCell(matrix.total)}</p>
    </div>
    <details className="account-sheet"><summary>Open comparison table</summary>
    <div className="sa-table-wrap" role="region" aria-label="Account comparison" tabIndex={0}><table className="sa-table ac-table" aria-label={rowLabel+" by "+colLabel}>
     <thead><tr><th scope="col">{rowLabel}</th>{matrix.columns.map(col=><th key={col} scope="col">{heading(view.col,col)}</th>)}<th scope="col">Total</th></tr></thead>
     <tbody>{matrix.rows.map(row=><tr key={row}><th scope="row">{heading(view.row,row)}</th>
      {matrix.columns.map(col=><td key={col}>{countCell(matrix.counts.get(row)?.get(col)??0,row,col)}</td>)}
      <td>{countCell(matrix.rowTotals.get(row)??0,row)}</td></tr>)}</tbody>
     <tfoot><tr><th scope="row">Total</th>{matrix.columns.map(col=><td key={col}>{countCell(matrix.columnTotals.get(col)??0,"",col)}</td>)}<td>{countCell(matrix.total)}</td></tr></tfoot>
    </table></div></details></>:<p className="sr-note">No accounts match this view.</p>}
    {matrix&&matrix.total===0&&matrix.rows.length>0&&matrix.columns.length>0?<p className="sr-note">No accounts match these filters.</p>:null}
    <p className="sr-note">Current records, grouped by registration or staff role assignment date in Philippine time. Access status is current, not historical, and “Not suspended” does not guarantee sign-in. Linked totals open matching users and suppliers only. Staff counts are aggregate-only.</p>

    {checkedAt?<p className="sr-note">Checked <time dateTime={checkedAt}>{new Intl.DateTimeFormat("en-PH",{dateStyle:"medium",timeStyle:"short",timeZone:"Asia/Manila"}).format(new Date(checkedAt))}</time> PHT</p>:null}
   </>}
  </div>
 </section>;
}
