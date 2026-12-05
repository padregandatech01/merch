import Link from "next/link";
import SupplierPanelHeader from "@/app/components/supplier-panel-header";
import type {requirePortal} from "@/lib/auth/authorization";
import {departmentId,supplierWorkPanelName} from "@/lib/portal/config";
import {readSupplierConversation} from "@/lib/portal/supplier-panel";
import {applicationStep,hasUnreadSupplierActivity} from "@/lib/portal/supplier-panel-state";
import "./supplier-workdesk.css";
type Identity=Awaited<ReturnType<typeof requirePortal>>;
const timeFormat=new Intl.DateTimeFormat("en-PH",{dateStyle:"medium",timeStyle:"short",timeZone:"Asia/Manila"});
export default async function SupplierPanel({identity,description,submitted,failed}:{identity:Identity;description:string;submitted:boolean;failed:boolean}){
 const {account,user,db}=identity;
 const [application,conversation,summary]=await Promise.all([db.from("supplier_applications").select("status").eq("user_id",user.id).maybeSingle(),readSupplierConversation(identity),db.rpc("merch_supplier_overview")]);
 const step=applicationStep(application.data?.status??null,!!application.error),relation=conversation.data,unread=hasUnreadSupplierActivity(relation);
 const verified=!application.error&&application.data?.status==="verified";
 const raw:Record<string,unknown>=!summary.error&&summary.data&&typeof summary.data==="object"&&!Array.isArray(summary.data)?summary.data:{};
 const fmt=(key:string)=>typeof raw[key]==="number"&&Number.isSafeInteger(raw[key])&&(raw[key] as number)>=0?(raw[key] as number).toLocaleString("en-PH"):"—";
 const workTitle=supplierWorkPanelName(account.account_type)??"Quotes & manufacturing";
 const statusTime=typeof relation?.last_message_at==="string"&&Number.isFinite(Date.parse(relation.last_message_at))?timeFormat.format(new Date(relation.last_message_at)):null;
 return <main className="sr-shell sp-panel supplier-desk merch" data-dept={departmentId}>
 <SupplierPanelHeader current="overview" displayName={account.display_name} accountType={account.account_type} canMessage={!!relation} title="Supply partner workspace" description={description}/>
 {submitted&&<p className="sr-alert" role="status">Application submitted for review.</p>}
 {failed&&<p className="sr-alert" role="alert">Update failed. Check your application before trying again.</p>}
 <div className="sw-status"><section><small>Supplier account</small><strong>{step.label}</strong>{!verified&&<p>{step.next}</p>}<Link href="/portal/application">{step.action} →</Link></section><section><small>Department conversation</small><strong>{conversation.error?"Unavailable":unread?"Unread activity":relation?"Up to date":"Not started"}</strong>{statusTime&&<p>Last activity {statusTime} PHT</p>}{relation?<Link href="/portal/messages">Open messages →</Link>:<p>{conversation.error?"Reload to check messages.":"Messages are available after a supplier relationship is established."}</p>}</section></div>
 {summary.error&&<p role="alert" className="sr-alert">Work summary unavailable. Open an individual workspace to check your records.</p>}
 <div className="sw-layout">
 <section className="sw-work"><header><h2>{workTitle}</h2>{verified&&<Link href="/portal/supply">Open workspace →</Link>}</header><div className="sw-metrics"><div><strong>{fmt("drafts")}</strong><span>Drafts</span></div><div><strong>{fmt("submitted")}</strong><span>Submitted offers</span></div></div>{!verified&&<p>Check your application to manage submissions.</p>}</section>
 <section className="sw-contracts"><header><h2>Supply contracts</h2><Link href="/portal/contracts">Open contracts →</Link></header><dl><div><dt>Recorded contracts</dt><dd>{fmt("contracts")}</dd></div><div><dt>Deliveries under review</dt><dd>{fmt("deliveries_under_review")}</dd></div><div><dt>Completed contracts</dt><dd>{fmt("completed_contracts")}</dd></div></dl></section>
 <section className="sw-money"><header><h2>Supply settlements</h2><Link href="/portal/settlements">Open settlements →</Link></header><dl><div><dt>Awaiting transfer</dt><dd>{fmt("awaiting_transfer")}</dd></div><div><dt>Awaiting reconciliation</dt><dd>{fmt("awaiting_reconciliation")}</dd></div><div><dt>Reconciled</dt><dd>{fmt("reconciled")}</dd></div><div><dt>Needs clarification</dt><dd>{fmt("settlement_attention")}</dd></div></dl></section>
 </div><p className="sw-account">Sign-in: {user.email??"Unavailable"}</p></main>;
}
