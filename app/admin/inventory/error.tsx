"use client";

import Link from "next/link";
import { useTransition } from "react";

export default function InventoryError({retry}: {retry: () => void}) {
  const [pending,start] = useTransition();
  return <main className="store-accounts"><header className="store-heading"><h1>Warehouse inventory</h1></header>
    <section className="store-list-card"><h2>Inventory is unavailable</h2>
      <p role="status">{pending ? "Retrying…" : "The warehouse report could not be loaded."}</p>
      <div className="sr-actions"><button disabled={pending} onClick={()=>start(retry)}>Try again</button>
        <Link href="/admin">Store overview</Link></div></section></main>;
}
