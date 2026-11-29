"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useTransition } from "react";
import styles from "./feedback.module.css";

export default function ErrorScreen({ reset, home = "/" }: { reset: () => void; home?: string }) {
  const [pending, startTransition] = useTransition();
  const router = useRouter();

  return <section className={styles.panel} aria-labelledby="page-error-title">
    <h1 id="page-error-title">This page couldn’t load</h1>
    <p role="alert">Try again to reload this page, or return to the home page.</p>
    <div className={styles.actions}>
      <button type="button" disabled={pending} onClick={() => startTransition(() => { router.refresh(); reset(); })}>
        {pending ? "Trying again…" : "Try again"}
      </button>
      <Link href={home}>Go to home</Link>
    </div>
    <span className={styles.srOnly} role="status">{pending ? "Trying again…" : ""}</span>
  </section>;
}
