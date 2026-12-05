import Link from "next/link";
import { requirePortal } from "@/lib/auth/authorization";
import { accountLabels, departmentId, isSupplier, supplierTypes } from "@/lib/portal/config";
import SubmitButton from "@/app/components/feedback/submit-button";
import { beginSupplierApplication } from "./actions";

export default async function SupplierWorkspace({searchParams}:{searchParams:Promise<{error?:string}>}) {
 const { user, db, account } = await requirePortal();
 const [{error}, relationship, application] = await Promise.all([
  searchParams,
  db.from("supplier_relationships").select("supplier_type,status").eq("user_id",user.id).maybeSingle(),
  db.from("supplier_applications").select("status").eq("user_id",user.id).maybeSingle()
 ]);
 const kind = isSupplier(account.account_type) ? account.account_type : relationship.data?.supplier_type;
 const ready = !relationship.error && (!relationship.data || relationship.data.status === "completed");
 return <main className="sr-shell sp-panel" data-dept={departmentId}>
  <header className="sr-top"><h1>Supplier workspace</h1><Link className="sr-link" href="/portal">Back to my account</Link></header>
  <section className="sr-card">
  {error && <p role="alert">The application could not be started. Review your existing supplier relationship or contact the department.</p>}
  {!ready ? relationship.data ?
    <Link className="sr-link" href="/invitation">Open supplier invitation</Link> :
    <p>Your supplier relationship needs department attention.</p> : kind ?
   <><h2>{accountLabels[kind] ?? "Supplier"}</h2>
     <Link className="sr-link" href="/portal/application">View supplier application</Link>
     {application.data?.status === "verified" && <p><Link className="sr-link" href="/portal/supplier/overview">Open supplier workspace</Link></p>}</> :
   <form className="sp-form" action={beginSupplierApplication}>
    <h2>Apply with your current account</h2>
    <label>Supplier type<select name="role" defaultValue="" required>
      <option value="" disabled>Choose a supplier type</option>
      {supplierTypes.map(role=><option key={role} value={role}>{accountLabels[role]}</option>)}
    </select></label>
    <SubmitButton pendingLabel="Opening application…">Start application</SubmitButton>
   </form>}
  </section>
 </main>;
}
