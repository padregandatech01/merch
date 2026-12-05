import Link from "next/link";
import {notFound,redirect} from "next/navigation";
import {requireAdmin} from "@/lib/auth/authorization";
import {createClient} from "@/lib/supabase/server";
import SubmitButton from "@/app/components/feedback/submit-button";
import "@/app/components/commercial.css";
import "@/app/components/settlement.css";

const base="/admin/refund-exceptions";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const cents=/^[1-9][0-9]{0,11}$/;
const money=(value:string)=>cents.test(value)?"₱"+(BigInt(value)/BigInt(100)).toLocaleString("en-PH")+"."+String(BigInt(value)%BigInt(100)).padStart(2,"0"):"Unavailable";
const date=(s:string)=>Number.isFinite(Date.parse(s))?new Intl.DateTimeFormat("en-PH",{dateStyle:"medium",timeStyle:"short",timeZone:"Asia/Manila"}).format(new Date(s))+" PHT":"Unavailable";
const labels:Record<string,string>={declined:"Finance declined",stale:"Expired or evidence changed",ready_for_signed_intake:"Locally reviewed — not authorized by HQ",awaiting_exact_review:"Awaiting exact finance review"};
type Proposal={id:string;amount:string;created_at:string;expires_at:string;evidence_ref:string;review_evidence:string|null;reviewed_at:string|null;status:string;can_review:boolean};
type ExchangeStatus={id:string;packet_digest:string|null;can_submit:boolean;submitted_at:string|null;disclosure_ref:string|null;status:string;decision_at:string|null;decision_valid_until:string|null};
const exchangeLabels:Record<string,string>={owner_declined:"Owner declined",decision_stale:"Owner decision expired or source changed",decision_delivered:"Owner approval delivered",submission_stale:"Submitted evidence is no longer current",submitted:"Submitted for HQ review",not_submitted:"Not submitted to HQ"};
type ExecutionStatus={proposal_id:string;command_id:string|null;status:string;admitted_at:string|null;confirmed_at:string|null};
const executionLabels:Record<string,string>={not_claimed:"Not claimed for execution",dispatch_claimed:"Dispatch claimed — provider confirmation pending",provider_confirmed:"Provider refund confirmed and recorded"};
type Workspace={eligible_amount:string|null;can_propose:boolean;proposals:Proposal[]};
async function save(assessment:string,f:FormData){"use server";await requireAdmin();
 if(!uuid.test(assessment))notFound();
 const route=base+"/"+assessment;
 const s=(key:string)=>String(f.get(key)??"").trim();
 const evidence=s("evidence"),op=s("op");
 if(!evidence||evidence.length>200||s("confirmed")!=="yes")redirect(route+"?result=error");
 const db=await createClient();
 if(op==="propose"&&cents.test(s("amount"))){
 const {error}=await db.rpc("commercial_propose_owner_refund",{p_assessment:assessment,p_amount:Number(s("amount")),p_evidence:evidence});
 redirect(route+"?result="+(error?"error":"saved"));
 }
 if(op==="submit"&&uuid.test(s("proposal"))&&/^[a-f0-9]{64}$/.test(s("digest"))){
 const {error}=await db.rpc("commercial_submit_refund_owner",{p_proposal:s("proposal"),p_digest:s("digest"),p_disclosure_ref:evidence});
 redirect(route+"?result="+(error?"error":"saved"));
 }
 if(op==="review"&&uuid.test(s("proposal"))&&["approve","decline"].includes(s("decision"))){
 const {error}=await db.rpc("commercial_review_owner_refund",{p_proposal:s("proposal"),p_approved:s("decision")==="approve",p_evidence:evidence});
 redirect(route+"?result="+(error?"error":"saved"));
 }
 redirect(route+"?result=error");
}
export default async function Page({params,searchParams}:{params:Promise<{assessment:string}>;searchParams:Promise<{result?:string}>}){
 await requireAdmin();const {assessment}=await params;if(!uuid.test(assessment))notFound();
 const q=await searchParams,db=await createClient();
 const {data,error}=await db.rpc("commercial_owner_refund_proposals",{p_assessment:assessment});
 const exchange=await db.rpc("commercial_refund_owner_exchange_status",{p_assessment:assessment});
 const execution=await db.rpc("commercial_exceptional_refund_execution_status",{p_assessment:assessment});
 const executionStates=!execution.error&&Array.isArray(execution.data)?execution.data as ExecutionStatus[]:null;
 const states=!exchange.error&&Array.isArray(exchange.data)?exchange.data as ExchangeStatus[]:null;
 const w=!error&&data&&Array.isArray(data.proposals)?data as Workspace:null;
 const action=save.bind(null,assessment);
 const available=w?.eligible_amount&&cents.test(w.eligible_amount);
 const active=w?.proposals.some(p=>p.status==="awaiting_exact_review"||p.status==="ready_for_signed_intake");
 return <main className="commercial settlement">
 <nav><Link href={base}>Exceptional payment review</Link></nav><header><h1>Exact refund review</h1><p>Review the exact amount, submit the permitted evidence and track the Owner decision. Track independently confirmed refund outcomes here.</p></header>
 {q.result&&<p role={q.result==="saved"?"status":"alert"}>{q.result==="saved"?"Local review recorded.":"Unable to record. Check the current source and authority."}</p>}
 {!w?<p role="alert">Current assessment unavailable.</p>:<>
 <section><h2>Current eligible amount</h2>{available?<strong>{money(w.eligible_amount!)}</strong>:<p>No exact refund amount available for this workflow. Reconciliation or further remedy review is required.</p>}
 {available&&w.can_propose&&!active&&<form action={action}><input type="hidden" name="op" value="propose"/><input type="hidden" name="amount" value={w.eligible_amount!}/><label>Verified amount evidence<input name="evidence" maxLength={200} required/></label><label className="commercial-check"><input name="confirmed" value="yes" type="checkbox" required/>I checked this exact amount against the source and supporting evidence.</label><SubmitButton pendingLabel="Recording…">Request finance review</SubmitButton></form>}</section>
 <section><h2>Proposal history</h2>{!w.proposals.length?<p>No exact amount proposals recorded.</p>:w.proposals.map(p=>{const state=states?.find(x=>x.id===p.id);const executionState=executionStates?.find(x=>x.proposal_id===p.id);return <article key={p.id}>
 <header><div><h3>{money(p.amount)}</h3><small>{date(p.created_at)}</small></div><strong>{labels[p.status]??"Unavailable"}</strong></header>
 <dl className="settlement-details"><dt>Expires</dt><dd>{date(p.expires_at)}</dd><dt>Amount evidence</dt><dd>{p.evidence_ref}</dd>{p.review_evidence&&<><dt>Finance evidence</dt><dd>{p.review_evidence}</dd></>}{p.reviewed_at&&<><dt>Reviewed</dt><dd>{date(p.reviewed_at)}</dd></>}</dl>
 {p.can_review&&<form action={action}><input type="hidden" name="op" value="review"/><input type="hidden" name="proposal" value={p.id}/><label>Decision<select name="decision" required defaultValue=""><option value="" disabled>Select decision</option><option value="approve">Approve exact amount for HQ intake</option><option value="decline">Decline amount</option></select></label><label>Independent evidence<input name="evidence" maxLength={200} required/></label><label className="commercial-check"><input name="confirmed" value="yes" type="checkbox" required/>I independently verified this exact amount and the evidence.</label><SubmitButton pendingLabel="Recording…">Record finance review</SubmitButton></form>}
 {!states?<p>HQ decision status unavailable.</p>:state&&<><p><strong>{exchangeLabels[state.status]??"Status unavailable"}</strong></p>{state.submitted_at&&<p>Submitted {date(state.submitted_at)}</p>}{state.decision_at&&<p>Decision delivered {date(state.decision_at)}</p>}{state.decision_valid_until&&<p>Decision validity: {date(state.decision_valid_until)}</p>}{state.can_submit&&state.packet_digest&&<form action={action}><input type="hidden" name="op" value="submit"/><input type="hidden" name="proposal" value={p.id}/><input type="hidden" name="digest" value={state.packet_digest}/><label>Disclosure review reference<input name="evidence" maxLength={200} required/></label><label className="commercial-check"><input name="confirmed" type="checkbox" value="yes" required/>I authorize disclosure of this exact minimized packet and verified the evidence available to the Owner.</label><SubmitButton pendingLabel="Submitting…">Submit to HQ</SubmitButton></form>}</>}
 {!executionStates?<p>Execution status unavailable.</p>:executionState&&executionState.status!=="not_claimed"&&<div><p><strong>{executionLabels[executionState.status]??"Execution status unavailable"}</strong></p>{executionState.admitted_at&&<p>Claimed {date(executionState.admitted_at)}</p>}{executionState.confirmed_at&&<p>Confirmed {date(executionState.confirmed_at)}</p>}</div>}
 </article>})}</section></>}
 </main>;
}
