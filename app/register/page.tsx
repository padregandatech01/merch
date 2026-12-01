import SubmitButton from "@/app/components/feedback/submit-button";
import AuthCard from "@/app/components/auth-card";
import Link from "next/link";
import {register} from "@/app/actions/auth";
import NewPasswordFields from "./password-fields";
const errors:Record<string,string>={invalid:"Check the form, matching passwords, and minimum 12-character password.",failed:"We could not create the buyer account. Try again.",configuration:"Registration is unavailable."};
export default async function BuyerRegistration({searchParams}:{searchParams:Promise<{error?:string;role?:string}>}){
 const {error,role}=await searchParams;
 return <AuthCard>
   <h1>Create an account</h1>
   <p>Shop merchandise and save your bag across devices. Suppliers can also apply here.</p>
   {error&&<p role="alert" className="store-message">{errors[error]??errors.failed}</p>}
   <form action={register}>
    <label>Account type<select name="account_type" defaultValue={role==="wholesaler" || role==="manufacturer" ? role : "buyer"}>
     <option value="buyer">Buyer</option>
     <option value="wholesaler">Wholesale supplier</option>
     <option value="manufacturer">Lead manufacturer</option>
    </select></label>
    <label htmlFor="store-email">Email address<input id="store-email" name="email" type="email" autoComplete="email" maxLength={254} required/></label>
    <NewPasswordFields/>
    <SubmitButton className="me-submit" pendingLabel="Creating account…">Create account</SubmitButton>
   </form>
   <p>Email confirmation may be required before you sign in.</p>
   <Link href="/login">Already have an account? Sign in</Link>
 </AuthCard>;
}
