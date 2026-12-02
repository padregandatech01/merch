import { redirectSignedIn } from "@/lib/auth/authorization";

export default async function Layout({ children }: { children: React.ReactNode }) {
  await redirectSignedIn();
  return <>{children}</>;
}
