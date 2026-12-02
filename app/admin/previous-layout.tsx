import { Package } from "lucide-react";
import SectionLinks, { MobileMenu, SupplierTabs } from "@/app/admin/components/section-links";
import { signOut } from "@/app/actions/auth";
import { requireAdmin } from "@/lib/auth/authorization";
export default async function MerchandiseLayout({children}:{children:React.ReactNode}) {
 const user=await requireAdmin();
 const username=user.email?.split("@")[0]??"Staff";
 return <div className="me-app">
   <aside className="me-app-nav"><div className="me-app-brand retail-wordmark"><Package aria-hidden="true"/>Loxada Merch</div><MobileMenu/><nav className="merch-desktop-menu" aria-label="Merchandise navigation"><SectionLinks homeLabel="Store overview"/></nav></aside>
   <div className="me-app-body"><header className="me-account-head"><div className="me-account-name"><b title={user.email}>{username}</b><span>Store administrator</span></div><form action={signOut}><button type="submit">Log out</button></form></header><SupplierTabs/>{children}</div>
 </div>;
}
