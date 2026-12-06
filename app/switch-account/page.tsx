import Link from "next/link";
import AuthCard from "@/app/components/auth-card";
import SubmitButton from "@/app/components/feedback/submit-button";
import {switchAccount} from "@/app/actions/auth";
import PasswordField from "../login/password-field";
import "../components/switch-account.css";
const messages:Record<string,string>={invalid:"Enter the email and password of the account you want to use.",configuration:"Authentication is unavailable.",session:"Could not end the current session. Try again, or return to your workspace."};
export default async function SwitchAccountPage({searchParams}:{searchParams:Promise<{error?:string}>}){
 const {error}=await searchParams;
 return <AuthCard><h1>Switch account</h1><p className="switch-account-note">Sign in with another account in this system. Your current session on this browser will end when you submit. Other devices will stay signed in.</p>{error&&<p role="alert">{messages[error]??messages.invalid}</p>}
 <form action={switchAccount}><label htmlFor="switch-email">Email or username</label><input id="switch-email" name="email" autoComplete="username" type="text" required maxLength={254}/><label htmlFor="me-pass">Password</label><PasswordField/><SubmitButton pendingLabel="Switching account…">Switch account</SubmitButton></form><Link className="switch-account-cancel" href="/login">Cancel and return</Link></AuthCard>;
}
