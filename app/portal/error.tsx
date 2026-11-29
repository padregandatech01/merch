"use client";

import ErrorScreen from "@/app/components/feedback/error-screen";

export default function ErrorBoundary({ reset }: { reset: () => void }) {
  return <ErrorScreen reset={reset} home="/portal" />;
}
