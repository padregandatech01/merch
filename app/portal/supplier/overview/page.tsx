import Link from "next/link";
import SupplierPanel from "@/app/components/supplier-panel";
import {requireSupplierPortal} from "@/lib/auth/authorization";
export default async function Page(){const identity=await requireSupplierPortal();return <><SupplierPanel identity={identity} description="Your submissions, conversations and contracts." submitted={false} failed={false}/><div className="sr-shell"><Link href="/portal">Back to main account</Link></div></>;}
