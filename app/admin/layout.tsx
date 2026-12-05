import { Package } from "lucide-react";
import SectionLinks, { SupplierTabs } from "@/app/admin/components/section-links";
import { signOut } from "@/app/actions/auth";
import { requireAdmin } from "@/lib/auth/authorization";
export default async function MerchandiseLayout({children}:{children:React.ReactNode}) {
 const user=await requireAdmin();
 const username=user.email?.split("@")[0]??"Staff";
 return <div className="me-app">
   <header className="store-toolbar"><div className="store-brand retail-wordmark"><Package aria-hidden="true"/>Loxada Merch</div><div className="store-toolbar-account"><div className="me-account-name"><b title={user.email}>{username}</b><span>Store administrator</span></div><form action={signOut}><button type="submit">Log out</button></form></div><nav className="store-operations-nav" aria-label="Store operations"><SectionLinks homeLabel="Overview"/></nav></header>
   <div className="me-app-body"><SupplierTabs/>{children}</div>
 </div>;
}
