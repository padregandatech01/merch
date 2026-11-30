"use client";

import { useLayoutEffect, useRef, useTransition, type FormEvent, type ReactNode } from "react";
import { useRouter } from "next/navigation";

type Selection = Record<string, string | string[]>;

export default function LiveAccountForm({ action, className, selection, children }: {
  action: string;
  className: string;
  selection: Selection;
  children: ReactNode;
}) {
  const router = useRouter();
  const formRef = useRef<HTMLFormElement>(null);
  const [pending, startTransition] = useTransition();

  // Keep controls mounted on navigation so keyboard focus and open sections survive.
  useLayoutEffect(() => {
    const form = formRef.current;
    if (!form) return;
    for (const control of Array.from(form.elements)) {
      if (control instanceof HTMLSelectElement && typeof selection[control.name] === "string") {
        control.value = selection[control.name] as string;
      }
      if (control instanceof HTMLInputElement && control.type === "checkbox") {
        const selected = selection[control.name];
        if (Array.isArray(selected)) control.checked = selected.includes(control.value);
      }
      if (control instanceof HTMLInputElement && control.type === "hidden" && typeof selection[control.name] === "string") {
        control.value = selection[control.name] as string;
      }
    }
  }, [selection]);

  function update(form: HTMLFormElement) {
    const url = new URL(action, window.location.href);
    url.search = "";
    for (const [name, value] of new FormData(form)) {
      if (typeof value === "string") url.searchParams.append(name, value);
    }
    startTransition(() => router.replace(url.pathname + url.search + url.hash, { scroll: false }));
  }

  function change(event: FormEvent<HTMLFormElement>) {
    const { target, currentTarget: form } = event;
    if (target instanceof HTMLSelectElement) {
      if (target.name === "cubePeriod" || target.name === "period") {
        const focus = form.elements.namedItem(target.name === "period" ? "focus" : "cubeFocus");
        if (focus instanceof HTMLInputElement) focus.value = "";
      }
      if (target.name === "timeLevel") {
        const row = form.elements.namedItem("row");
        const col = form.elements.namedItem("col");
        if (row instanceof HTMLSelectElement && col instanceof HTMLSelectElement && row.value !== "time" && col.value !== "time") {
          if (row.value === "account") col.value = "account";
          row.value = "time";
        }
      }
      if (target.name === "row" || target.name === "col") {
        const other = form.elements.namedItem(target.name === "row" ? "col" : "row");
        if (other instanceof HTMLSelectElement && other.value === target.value) {
          const previous = selection[target.name];
          other.value = typeof previous === "string" && previous !== target.value
            ? previous : target.value === "account" ? "time" : "account";
        }
      }
    } else if (!(target instanceof HTMLInputElement && target.type === "checkbox")) {
      return;
    }
    update(form);
  }

  return <form ref={formRef} action={action} method="get" className={className} aria-label="Report filters"
    onChange={change} onSubmit={event => { event.preventDefault(); update(event.currentTarget); }}>
    {children}
    <noscript><button type="submit">Update results</button></noscript>
    <p role="status" className="text-sm min-h-5 col-span-full">
      {pending ? "Updating results… Showing the previous results below." : ""}
    </p>
  </form>;
}
