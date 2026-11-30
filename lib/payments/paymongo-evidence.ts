import { createHmac, timingSafeEqual } from "node:crypto";

export const orderPattern = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i;
export const sessionPattern = /^cs_[A-Za-z0-9]+$/;

type JsonObject = Record<string, unknown>;
function object(value: unknown): JsonObject | undefined {
  return value && typeof value === "object" && !Array.isArray(value) ? value as JsonObject : undefined;
}

export function checkSignature(raw: string, header: string, secret: string, live: boolean, now = Date.now()) {
  const fields = new Map<string, string>();
  for (const entry of header.split(",")) {
    const [key, value, extra] = entry.trim().split("=");
    if (!key || value === undefined || extra !== undefined || fields.has(key)) return false;
    fields.set(key,value);
  }
  const timestamp = fields.get("t") ?? "";
  const signature = fields.get(live ? "li" : "te") ?? "";
  if (!/^\d{10}$/.test(timestamp) || Math.abs(now/1000 - Number(timestamp)) > 300 ||
      !/^[a-fA-F0-9]{64}$/.test(signature)) return false;
  const expected = createHmac("sha256",secret).update(timestamp + "." + raw, "utf8").digest();
  return timingSafeEqual(expected,Buffer.from(signature,"hex"));
}

export function checkoutUrl(value: unknown) {
  if (typeof value !== "string") return null;
  const url = URL.parse(value);
  return url?.origin === "https://checkout.paymongo.com" && !url.username && !url.password && url.pathname !== "/"
    ? url.toString() : null;
}

export function paidCheckout(payload: unknown, live: boolean) {
  const event = object(object(payload)?.data);
  const attributes = event?.type === "event" ? object(event.attributes) : event;
  if (attributes?.type !== "checkout_session.payment.paid" || attributes.livemode !== live) return null;
  const session = object(attributes.data);
  const checkout = object(session?.attributes);
  const sessionId = session?.id;
  const orderId = checkout?.reference_number;
  if (session?.type !== "checkout_session" || typeof sessionId !== "string" || !sessionPattern.test(sessionId) ||
      typeof orderId !== "string" || !orderPattern.test(orderId) || !Array.isArray(checkout?.payments)) return null;
  const paid = checkout.payments.map(object).filter(payment => object(payment?.attributes)?.status === "paid");
  if (paid.length !== 1) return null;
  const chargeId = paid[0]?.id;
  const payment = object(paid[0]?.attributes);
  const amount = payment?.amount;
  const currency = payment?.currency;
  const paidAt = payment?.paid_at;
  if (typeof chargeId !== "string" || !/^pay_[A-Za-z0-9]+$/.test(chargeId) ||
      typeof amount !== "number" || !Number.isSafeInteger(amount) || amount <= 0 ||
      typeof currency !== "string" || !/^[A-Z]{3}$/.test(currency) ||
      typeof paidAt !== "number" || !Number.isSafeInteger(paidAt) || paidAt < 1 || paidAt > Math.floor(Date.now()/1000)+300) return null;
  const ref = typeof event?.id === "string" && /^evt_[A-Za-z0-9]+$/.test(event.id) ? event.id : sessionId+":"+chargeId;
  return {orderId,sessionId,chargeId,amount,currency,paidAt:new Date(paidAt*1000).toISOString(),ref};
}
