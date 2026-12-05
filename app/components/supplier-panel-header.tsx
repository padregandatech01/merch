import {LocalPortalChrome} from "@/app/components/portal-chrome";
import WorkspaceSwitch from "./workspace-switch";
import SubmitButton from "@/app/components/feedback/submit-button";
import Link from "@/app/components/workspace-link";
import { signOut } from "@/app/actions/auth";
import { accountLabels, departmentName, supplierWorkPanelName } from "@/lib/portal/config";

type SupplierPanelHeaderProps = {
  current: "overview" | "supply" | "application" | "messages";
  displayName: string;
  accountType: string;
  canMessage?: boolean;
  title: string;
  description?: string;
};

export default function SupplierPanelHeader({
  current,
  displayName,
  accountType,
  canMessage,
  title,
  description,
}: SupplierPanelHeaderProps) {
  const workPanel = supplierWorkPanelName(accountType);
  const inAccount = current === "application" || current === "messages";

  return <>
    <header className="sr-top sp-head">
      <div>
        <span className="sr-kicker">{departmentName} / Supplier panel</span>
        <h1>{title}</h1>
        <p>{displayName} · {accountLabels[accountType] ?? "Supplier"}</p>
        {description ? <p>{description}</p> : null}
      </div>
      <LocalPortalChrome><div><WorkspaceSwitch from="supplier"/><form action={signOut}>
        <SubmitButton className="sp-signout" pendingLabel="Signing out…">Sign out</SubmitButton>
      </form></div></LocalPortalChrome>
    </header>
    <LocalPortalChrome><nav className="sp-nav supply-operations-nav" aria-label="Supplier panel navigation">
      <Link href="/portal/supplier/overview" aria-current={current === "overview" ? "page" : undefined}>Overview</Link>
      {workPanel ? (
        <Link href="/portal/supply" aria-current={current === "supply" ? "page" : undefined}>{workPanel}</Link>
      ) : null}
      <Link href="/portal/contracts">Contracts</Link>
      <Link href="/portal/settlements">Settlements</Link>
      <Link href="/portal/messages" aria-current={current==="messages"?"page":undefined}>Messages</Link>
      <Link href="/portal/application" aria-current={current==="application"?"page":undefined}>Application</Link>
    </nav></LocalPortalChrome>
  </>;
}
