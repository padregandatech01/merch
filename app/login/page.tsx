import SubmitButton from "@/app/components/feedback/submit-button";
import AuthCard from "@/app/components/auth-card";
import Link from "next/link";
import {signIn} from "@/app/actions/auth";
import {redirectSignedIn} from "@/lib/auth/authorization";
import PasswordField from "./password-field";
const messages:Record<string,string>={invalid:"Incorrect email or password.",unconfirmed:"Verify your email before signing in.",suspended:"This account has been suspended. Contact the department administrator.",unauthorized:"This account is not authorized for this department.",configuration:"Authentication is not configured.","invalid-link":"The verification link is invalid or expired."};
export default async function Login({searchParams}:{searchParams:Promise<{error?:string;notice?:string;shop_q?:string}>}) {
 await redirectSignedIn();
 const p=await searchParams;
 const shopQuery=typeof p.shop_q==="string"?p.shop_q.trim().slice(0,100):"";
 const error=p.error?messages[p.error]??messages.invalid:null;
 const notice=p.notice==="password-reset"?"Password updated. Sign in with your new password.":p.notice==="check-email"?"If registration was accepted, check your email for a confirmation link.":null;
return <AuthCard><h1>Sign in</h1><p>Access your shop, supplier workspace, or store administration.</p>
 {error&&<p role="alert" className="me-alert">{error}</p>}{notice&&<p role="status">{notice}</p>}
 <form action={signIn}>{shopQuery&&<input type="hidden" name="shop_q" value={shopQuery}/>}<label htmlFor="me-email">Email or username</label><input id="me-email" name="email" type="text" autoComplete="username" required/>
 <label htmlFor="me-pass">Password</label><PasswordField/><Link className="mt-3 inline-block text-sm font-semibold underline underline-offset-4" href="/forgot-password">Forgot password?</Link>
      <SubmitButton className="me-submit" pendingLabel="Signing in…">Sign in</SubmitButton></form>
 <p><Link className="portal-inline-link" href="/register">Create buyer account</Link></p>
 <p><Link href={shopQuery?"/shop?"+new URLSearchParams({q:shopQuery}):"/shop"}>Browse without signing in</Link></p>
 </AuthCard>;
}
