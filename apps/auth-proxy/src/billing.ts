import { Env } from "./env";
import { hmacSha256, toHex } from "./crypto";

export interface BillingStatus {
  active: boolean;
  plan: string; // dev | none | comp | paid
  subStatus: string | null;
}

/**
 * The billing seam. Resolution order:
 *  1. BILLING_DISABLED=true  -> everyone active (local dev)
 *  2. plan='comp'            -> active (coupon redeemed)
 *  3. plan='paid'            -> active while the mirrored Stripe status is good
 * Status is read from D1 (mirrored by webhooks) — never a live Stripe call
 * on the request path.
 */
export async function billingStatusFor(env: Env, phoneHash: string): Promise<BillingStatus> {
  if (env.BILLING_DISABLED === "true") return { active: true, plan: "dev", subStatus: null };
  const row = await env.DB.prepare(`SELECT plan, sub_status FROM users WHERE phone_hash = ?`)
    .bind(phoneHash)
    .first<{ plan: string; sub_status: string | null }>();
  const plan = row?.plan ?? "none";
  const subStatus = row?.sub_status ?? null;
  const active =
    plan === "comp" || (plan === "paid" && ["active", "trialing"].includes(subStatus ?? ""));
  return { active, plan, subStatus };
}

/** COUPON_CODES is a comma-separated secret, e.g. "FAMILY2026,SHUL-BETA". */
export function isValidCoupon(env: Env, code: string): boolean {
  const codes = (env.COUPON_CODES ?? "")
    .split(",")
    .map((c) => c.trim())
    .filter(Boolean);
  return codes.length > 0 && codes.includes(code.trim());
}

/** Create a Stripe Checkout session (subscription mode); returns the URL to open. */
export async function createCheckoutSession(env: Env, phoneHash: string): Promise<string> {
  if (!env.STRIPE_SECRET_KEY || !env.STRIPE_PRICE_ID) {
    throw new Error("Stripe not configured (STRIPE_SECRET_KEY / STRIPE_PRICE_ID)");
  }
  const params = new URLSearchParams({
    mode: "subscription",
    "line_items[0][price]": env.STRIPE_PRICE_ID,
    "line_items[0][quantity]": "1",
    client_reference_id: phoneHash, // ties the webhook back to our user
    success_url: env.BILLING_SUCCESS_URL ?? "https://safechat.invalid/billing/success",
    cancel_url: env.BILLING_CANCEL_URL ?? "https://safechat.invalid/billing/cancel",
  });
  const res = await fetch("https://api.stripe.com/v1/checkout/sessions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${env.STRIPE_SECRET_KEY}`,
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: params,
  });
  if (!res.ok) throw new Error(`Stripe checkout failed (${res.status}): ${await res.text()}`);
  const j = (await res.json()) as { url?: string };
  if (!j.url) throw new Error("Stripe returned no checkout URL");
  return j.url;
}

/** Verify Stripe-Signature header: HMAC-SHA256 of "{t}.{payload}", 5 min tolerance. */
export async function verifyStripeSignature(
  env: Env,
  payload: string,
  header: string | undefined,
): Promise<boolean> {
  const secret = env.STRIPE_WEBHOOK_SECRET;
  if (!secret || !header) return false;
  let t: string | undefined;
  const v1s: string[] = [];
  for (const part of header.split(",")) {
    const [k, v] = part.split("=", 2);
    if (k?.trim() === "t") t = v;
    if (k?.trim() === "v1" && v) v1s.push(v);
  }
  if (!t || v1s.length === 0) return false;
  if (Math.abs(Date.now() / 1000 - Number(t)) > 300) return false;
  const expected = toHex(await hmacSha256(secret, `${t}.${payload}`));
  return v1s.includes(expected);
}

/** Apply a verified Stripe webhook event to the D1 mirror. */
export async function applyStripeEvent(env: Env, event: { type?: string; data?: { object?: Record<string, unknown> } }): Promise<void> {
  const type = event.type ?? "";
  const obj = event.data?.object ?? {};
  switch (type) {
    case "checkout.session.completed": {
      const phoneHash = obj["client_reference_id"];
      const customer = obj["customer"];
      if (typeof phoneHash === "string" && typeof customer === "string") {
        await env.DB.prepare(
          `UPDATE users SET stripe_customer = ?, plan = 'paid', sub_status = 'active' WHERE phone_hash = ?`,
        )
          .bind(customer, phoneHash)
          .run();
      }
      break;
    }
    case "customer.subscription.updated":
    case "customer.subscription.deleted": {
      const customer = obj["customer"];
      const status = type.endsWith("deleted") ? "canceled" : obj["status"];
      if (typeof customer === "string" && typeof status === "string") {
        await env.DB.prepare(`UPDATE users SET sub_status = ? WHERE stripe_customer = ?`)
          .bind(status, customer)
          .run();
      }
      break;
    }
  }
}
