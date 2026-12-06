"use client";
import SwitchAccountLink from "@/app/components/switch-account-link";

import {createContext,useContext,useEffect,useRef,type ReactNode} from "react";
import {usePathname,useSearchParams} from "next/navigation";
import Link from "./workspace-link";
import SubmitButton from "./feedback/submit-button";
import {signOut} from "@/app/actions/auth";
import {departmentId,accountLabels,isSupplier,supplierWorkPanelName} from "@/lib/portal/config";
import {portalMode,activePortalPath,customerItems,supplierItems,type NavItem} from "@/lib/portal/navigation-model";
const ChromeContext=createContext(false);
export function LocalPortalChrome({children}:{children:ReactNode}){return useContext(ChromeContext)?null:children;}
export function PortalContentOnly({children}:{children:ReactNode}){return useContext(ChromeContext)?children:null;}
type Identity={accountType:string;displayName:string;linkedType:string|null;switchDestination:string|null};
export default function PortalChrome({children,identity}:{children:ReactNode;identity:Identity}){
 const path=usePathname(),query=useSearchParams();
 const accountMenu=useRef<HTMLDetailsElement>(null),businessMenu=useRef<HTMLDetailsElement>(null);
 useEffect(()=>{if(accountMenu.current)accountMenu.current.open=false;if(businessMenu.current)businessMenu.current.open=false;},[path]);
 const mode=portalMode(path,isSupplier(identity.accountType),identity.linkedType,departmentId);
 if(mode==="immersive")return <ChromeContext.Provider value={false}>{children}</ChromeContext.Provider>;
 const role=mode==="supplier"?(isSupplier(identity.accountType)?identity.accountType:identity.linkedType??identity.accountType):identity.accountType;
 const supplier=supplierItems(departmentId,supplierWorkPanelName(role)??"My work");
 const primary=mode==="supplier"?supplier.primary:customerItems(departmentId,query.get("q")??"",query.get("page")??"");
 const item=(x:NavItem)=><Link key={x.href} href={x.href} aria-current={activePortalPath(path,x.href,mode)?"page":undefined}>{x.label}</Link>;
 const switchTo=mode==="supplier"&&!isSupplier(identity.accountType)?"/portal":mode==="customer"?identity.switchDestination:null;
 return <ChromeContext.Provider value={true}><div className="portal-workspace" data-mode={mode}>
  <a className="pc-skip" href="#portal-main">Skip to content</a>
  <header className="pc-header"><div className="pc-top">
   <Link className="pc-brand" href={mode==="supplier"?"/portal/supplier/overview":"/portal"}>Loxada Merch</Link>
   <details ref={accountMenu} className="pc-account"><summary><span className="pc-person">{identity.displayName}</span><span className="pc-role">{accountLabels[role]??"Account"}</span></summary>
    <div className="pc-menu"><strong>{identity.displayName}</strong><small>{accountLabels[role]??"Account"}</small>{switchTo&&<Link href={switchTo}>{switchTo==="/portal"?"Switch to customer account":switchTo==="/invitation"?"Supplier invitation":"Switch to supplier account"}</Link>}<SwitchAccountLink/><form action={signOut}><SubmitButton pendingLabel="Signing out…">Sign out</SubmitButton></form></div>
   </details></div>
   <nav className="pc-nav" aria-label={mode==="supplier"?"Supplier workspace":"Customer workspace"}>{primary.map(item)}{mode==="supplier"&&supplier.secondary.length>0&&<details ref={businessMenu} className="pc-business" data-active={supplier.secondary.some(x=>activePortalPath(path,x.href,mode))}><summary>Procurement &amp; finance</summary><div className="pc-menu">{supplier.secondary.map(item)}</div></details>}</nav>
  </header>
  <div className="pc-content" id="portal-main" tabIndex={-1}>{children}</div>
 </div></ChromeContext.Provider>;
}
