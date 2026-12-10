import Link from "next/link";
import { notFound } from "next/navigation";
import { requirePortal } from "@/lib/auth/authorization";
import { createClient } from "@/lib/supabase/server";

type Sample = {
  id: string;
  title: string;
  summary: string;
  content: { variant?: string };
};

export default async function Samples({ searchParams }: { searchParams: Promise<{ q?: string }> }) {
  const { user, account } = await requirePortal();
  if (account.account_type !== "buyer" || user.app_metadata.loxada_demo !== true) notFound();

  const params = await searchParams;
  const query = typeof params.q === "string" ? params.q.trim().slice(0, 100) : "";
  const db = await createClient();
  const { data, error } = await db.rpc("school_customer_samples", { p_query: query });
  const samples: Sample[] | null = !error && Array.isArray(data) ? data : null;

  return <main className="sr-shell sp-panel" data-dept="merch">
    <header className="sr-top"><h1>Classroom product concepts</h1><Link href="/portal">Back to shop</Link></header>
    {query && <p><Link href="/portal/samples">See all concepts</Link></p>}
    {!samples ? <p role="alert">Product concepts could not load.</p>
      : samples.length === 0 ? <p>No concepts match this selection.</p>
      : <ul className="sr-list">{samples.map(sample => <li className="sr-card" key={sample.id}>
        <h2>{sample.title}</h2><p>{sample.summary}</p>
        {sample.content.variant && <p>{sample.content.variant}</p>}
      </li>)}</ul>}
  </main>;
}
