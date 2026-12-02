import { signOut } from "@/app/actions/auth";

export default function BlankWorkspace({ accountType }: { accountType: string }) {
  return (
    <main style={{ position: "relative", minHeight: "100dvh", background: "#fff", color: "#111", fontFamily: "system-ui, sans-serif", boxSizing: "border-box" }}>
      <header style={{ display: "flex", justifyContent: "space-between", alignItems: "center", flexWrap: "wrap", gap: 12, padding: "16px 20px", borderBottom: "1px solid #e5e7eb", boxSizing: "border-box" }}>
        <span style={{ fontSize: 16, fontWeight: 600 }}>{accountType}</span>
        <form action={signOut} style={{ margin: 0 }}>
          <button type="submit" style={{ minHeight: 44, padding: "8px 16px", border: "1px solid #d1d5db", borderRadius: 6, color: "#111", background: "#fff", cursor: "pointer", font: "inherit" }}>Log out</button>
        </form>
      </header>
    </main>
  );
}
