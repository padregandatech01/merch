import SubmitButton from "@/app/components/feedback/submit-button";
import AuthCard from "@/app/components/auth-card";
import Link from "next/link";
import {register} from "@/app/actions/auth";
import NewPasswordFields from "./password-fields";
const errors:Record<string,string>={invalid:"Check the form, matching passwords, and minimum 12-character password.",failed:"We could not create the buyer account. Try again.",configuration:"Registration is unavailable."};
export default async function BuyerRegistration({searchParams}:{searchParams:Promise<{error?:string}>}){
 const {error}=await searchParams;
 return <AuthCard>
   <h1>Create a buyer account</h1>
   <p>Shop merchandise and save your bag across devices. Suppliers join by invitation.</p>
   {error&&<p role="alert" className="store-message">{errors[error]??errors.failed}</p>}
   <form action={register}>
    <input type="hidden" name="account_type" value="buyer"/>
    <label htmlFor="store-name">Your name<input id="store-name" name="display_name" autoComplete="name" minLength={2} maxLength={80} required/></label>
    <label htmlFor="store-email">Email address<input id="store-email" name="email" type="email" autoComplete="email" maxLength={254} required/></label>
    <NewPasswordFields/>
    <SubmitButton className="me-submit" pendingLabel="Creating buyer account…">Create buyer account</SubmitButton>
   </form>
   <p>Email confirmation may be required before you sign in.</p>
   <Link href="/login">Already have an account? Sign in</Link>
 </AuthCard>;
}
