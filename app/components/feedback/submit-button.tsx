"use client";

import { useFormStatus } from "react-dom";
import type { ComponentPropsWithoutRef } from "react";
import styles from "./feedback.module.css";

type SubmitButtonProps = Omit<ComponentPropsWithoutRef<"button">, "type"> & {
  pendingLabel: string;
};

export default function SubmitButton({ children, pendingLabel, disabled, ...props }: SubmitButtonProps) {
  const { pending } = useFormStatus();

  return <>
    <button {...props} type="submit" disabled={disabled || pending} aria-busy={pending}>
      {pending ? pendingLabel : children}
    </button>
    <span className={styles.srOnly} role="status">{pending ? pendingLabel : ""}</span>
  </>;
}
