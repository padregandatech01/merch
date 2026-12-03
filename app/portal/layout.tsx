import {requirePortal} from "@/lib/auth/authorization";
export default async function Layout({children}:{children:React.ReactNode}) { await requirePortal(); return <>{children}</>; }
