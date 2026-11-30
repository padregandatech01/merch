"use server";

import { revalidatePath } from "next/cache";
import { requirePortal } from "@/lib/auth/authorization";

export async function changeCart(listing: string, quantity: number, price: number, revision: number) {
  const { db } = await requirePortal();
  const { data, error } = await db.rpc("merch_set_cart_line", {
    p_listing: listing, p_quantity: quantity, p_price: price, p_revision: revision,
  });
  revalidatePath("/portal");
  revalidatePath("/portal/bag");
  if (error) return "Your bag could not be updated. Try again.";
  switch (data) {
    case "saved": return "Bag updated.";
    case "stale": return "Your bag changed on another device. Review its current contents.";
    case "stock": return "This quantity is no longer available.";
    case "price": return "The price changed. Review the latest price before adding this item.";
    default: return "This change could not be saved.";
  }
}
