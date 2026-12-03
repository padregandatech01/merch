import {redirect} from "next/navigation";
import {requireAdmin} from "@/lib/auth/authorization";
export default async function Page(){await requireAdmin();redirect("/admin/reports");}
