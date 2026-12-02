import Link from "next/link";
import { requireAdmin } from "@/lib/auth/authorization";
import { createAdminClient } from "@/lib/supabase/admin";
import { departmentId } from "@/lib/portal/config";
import SubmitButton from "@/app/components/feedback/submit-button";
import { assignBrief } from "./actions";

type Brief = { id: string; title: string; revision: number; scope: string; starts_at: string; expires_at: string; assigned: number };
type Supplier = { id: string; name: string };
const date = new Intl.DateTimeFormat("en-PH", { dateStyle: "medium", timeStyle: "short", timeZone: "Asia/Manila" });
const messages: Record<string, string> = {
  assigned: "The brief is assigned. The supplier can open it from their workspace during the submission window.",
  qualification: "The supplier's qualification changed. Open the current supplier record before trying again.",
  unavailable: "This approved brief is unavailable. Refresh and check the assignment details.",
  denied: "This assignment is unavailable to your account.",
  invalid: "Choose an eligible supplier."
};

export default async function ProjectBriefs({ searchParams }: { searchParams: Promise<{ result?: string }> }) {
  const staff = await requireAdmin();
  const [params, response] = await Promise.all([
    searchParams,
    createAdminClient()?.rpc("department_brief_assignments", { p_staff: staff.id })
  ]);
  const data = !response?.error && response?.data ? response.data as { briefs: Brief[]; suppliers: Supplier[] } : null;
  const result = params.result;
  const notice = result && Object.hasOwn(messages, result) ? messages[result] : null;
  return <main className="sr-shell" data-dept={departmentId}>
    <Link className="sr-link" href="/admin/relations">Back to suppliers</Link>
    <header className="sr-top"><div><h1>Project briefs</h1><p>Assign an approved brief to a qualified manufacturer. The supplier can then submit a proposal.</p></div></header>
    {notice && <p role={result === "assigned" ? "status" : "alert"} className="sr-alert">{notice}</p>}
    {!data ? <p role="alert">Project briefs could not be loaded.</p> :
      data.briefs.length === 0 ? <section className="sr-card"><h2>No approved briefs assigned to you</h2>
        <p>A brief appears here when its approval and your authority to assign it have been recorded.</p></section> :
      data.briefs.map(brief => <section key={brief.id} className="sr-card">
        <h2>{brief.title}</h2>
        <p>Revision {brief.revision} · {brief.assigned} assigned</p>
        <p>{date.format(new Date(brief.starts_at))} through {date.format(new Date(brief.expires_at))} PHT</p>
        <details><summary>Scope of work</summary><p className="sp-statement">{brief.scope}</p></details>
        {data.suppliers.length ? <form className="sp-form" action={assignBrief}>
          <input type="hidden" name="approval" value={brief.id}/>
          <label>Qualified supplier<select name="qualification" required defaultValue="">
            <option value="" disabled>Choose a supplier</option>
            {data.suppliers.map(supplier => <option key={supplier.id} value={supplier.id}>{supplier.name}</option>)}
          </select></label>
          <SubmitButton pendingLabel="Assigning…">Assign brief</SubmitButton>
        </form> : <p>No current supplier qualifications are eligible.</p>}
      </section>)}
  </main>;
}
