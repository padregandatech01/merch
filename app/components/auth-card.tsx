import type { ReactNode } from "react";
import { Package } from "lucide-react";

export default function AuthCard({ children }: { children: ReactNode }) {
  return <main className="retail-auth">
    <div className="retail-brandwall">
      <div className="retail-wordmark"><Package aria-hidden="true"/> Loxada Merch</div>
      <div className="parcel-scene" aria-hidden="true"><div className="parcel-box"><span className="parcel-tape"/><span className="parcel-sticker"/></div></div>
    </div>
    <section className="me-entry-card">{children}</section>
  </main>;
}
