import Link from "next/link";
import AuthCard from "@/app/components/auth-card";
import SubmitButton from "@/app/components/feedback/submit-button";
import {switchAccount,useRememberedAccount,removeRememberedAccount} from "@/app/actions/auth";
import {savedAccounts,activeIdentity} from "@/lib/supabase/remembered";
import PasswordField from "../login/password-field";
import "../components/switch-account.css";
const messages:Record<string,string>={invalid:"Incorrect email or password. Your current account is unchanged.",configuration:"Authentication is unavailable.",session:"Could not switch sessions. Please sign in again.",expired:"That remembered session expired. Add the account again.",unauthorized:"This account is not authorized in this system.",limit:"Five accounts maximum. Remove a remembered account before adding another."};
export default async function SwitchAccountPage({searchParams}:{searchParams:Promise<{error?:string}>}){
 const {error}=await searchParams;const [accounts,current]=await Promise.all([savedAccounts(),activeIdentity()]);
 return <AuthCard><h1>Switch account</h1>{error&&<p role="alert">{messages[error]??messages.invalid}</p>}
 {current&&<p className="switch-account-note"><strong>Current account</strong><br/>{current.email??"Signed in"}</p>}
 {accounts.filter(a=>a.id!==current?.id).length>0&&<section aria-label="Remembered accounts" className="remembered-list"><h2>Remembered accounts</h2>{accounts.filter(a=>a.id!==current?.id).map(a=><div key={a.id} className="remembered-row"><form action={useRememberedAccount}><input type="hidden" name="id" value={a.id}/><SubmitButton pendingLabel="Switching…">{a.email}</SubmitButton></form><form action={removeRememberedAccount}><input type="hidden" name="id" value={a.id}/><button type="submit" aria-label={"Remove "+a.email}>Remove</button></form></div>)}</section>}
 <h2>Add another account</h2><p className="switch-account-note">Sign in once, then switch between remembered accounts with one tap for up to 24 hours on this browser. Only use this on a trusted device. Signing out clears remembered accounts from this browser.</p>
 <form action={switchAccount}><label htmlFor="switch-email">Email or username</label><input id="switch-email" name="email" autoComplete="username" type="text" required maxLength={254}/><label htmlFor="me-pass">Password</label><PasswordField/>{current&&<label className="remember-choice"><input type="checkbox" name="remember" value="yes" required/>Remember my current account on this trusted device</label>}<SubmitButton pendingLabel="Adding account…">Add &amp; switch</SubmitButton></form><Link className="switch-account-cancel" href="/login">Cancel and return</Link></AuthCard>;
}
