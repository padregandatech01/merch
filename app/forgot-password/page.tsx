import SubmitButton from "@/app/components/feedback/submit-button";
import Link from "next/link";
import AuthCard from "@/app/components/auth-card";
import { requestPasswordRecovery } from "@/app/actions/password-recovery";

export const metadata = { title: "Forgot password" };

export default async function ForgotPasswordPage({ searchParams }: {
  searchParams: Promise<{ error?: string; notice?: string }>;
}) {
  const { error, notice } = await searchParams;
  const sent = notice === "sent";
  const message = error === "email" ? "Enter a valid email address."
    : error === "invalid-link" ? "This reset link is invalid or expired. Request a new link."
    : error === "unavailable" ? "Password reset is temporarily unavailable." : null;

  return (
    <AuthCard>
      <h1>Forgot password?</h1>
      {message ? <p className="me-alert" role="alert">{message}</p> : null}
      {sent ? (
        <p role="status">If an account uses that email, you’ll receive a reset link. Open it on the device where you want to reset your password.</p>
      ) : (
        <form action={requestPasswordRecovery}>
          <label htmlFor="recovery-email">Sign-in email</label>
          <input id="recovery-email" name="email" type="email" autoComplete="email" maxLength={254} required />
          <SubmitButton className="me-submit" pendingLabel="Sending reset link…">Send reset link</SubmitButton>
        </form>
      )}
      <Link className="mt-3 inline-block text-sm font-semibold underline underline-offset-4" href="/login">Back to sign in</Link>
    </AuthCard>
  );
}
