import { Hono, MiddlewareHandler } from "hono";
import { cors } from "hono/cors";
import { Env, SessionClaims } from "./env";
import { sha256Hex, signJwt, verifyJwt } from "./crypto";
import { provisionMatrixUser } from "./matrix";
import { livekitToken } from "./livekit";
import { smsSenderFor } from "./sms";
import {
  applyStripeEvent,
  billingStatusFor,
  createCheckoutSession,
  isValidCoupon,
  verifyStripeSignature,
} from "./billing";

type Variables = { session: SessionClaims };
const app = new Hono<{ Bindings: Env; Variables: Variables }>();

app.use("*", cors());

app.get("/health", (c) => c.json({ ok: true, service: "safechat-auth-proxy" }));

// ---------- helpers ----------

/** Very forgiving E.164 normalization for dev. Replace with libphonenumber in prod. */
function normalizePhone(raw: string): string | null {
  const digits = raw.replace(/[^\d]/g, "");
  if (digits.length < 8 || digits.length > 15) return null;
  return `+${digits}`;
}

const OTP_TTL_MS = 5 * 60 * 1000;
const MAX_OTP_ATTEMPTS = 5;

// ---------- auth ----------

const OTP_RESEND_COOLDOWN_MS = 60 * 1000;

app.post("/auth/request-otp", async (c) => {
  const { phone } = await c.req.json<{ phone?: string }>().catch(() => ({}) as { phone?: string });
  const e164 = phone ? normalizePhone(phone) : null;
  if (!e164) return c.json({ error: "invalid_phone" }, 400);

  // Resend throttle: an unexpired code's send time is expires_at - TTL.
  const existing = await c.env.DB.prepare(`SELECT expires_at FROM otp_codes WHERE phone_e164 = ?`)
    .bind(e164)
    .first<{ expires_at: number }>();
  if (existing) {
    const sentAt = existing.expires_at - OTP_TTL_MS;
    if (Date.now() - sentAt < OTP_RESEND_COOLDOWN_MS) {
      return c.json({ error: "resend_too_soon", retry_after_seconds: 60 }, 429);
    }
  }

  const code = String(Math.floor(100000 + Math.random() * 900000));

  // Send BEFORE storing: a failed SMS shouldn't overwrite a still-valid code.
  let devCode: string | undefined;
  try {
    devCode = await smsSenderFor(c.env).send(e164, code);
  } catch (e) {
    console.error(`OTP send failed for ${e164}: ${e}`);
    return c.json({ error: "sms_send_failed" }, 502);
  }

  await c.env.DB.prepare(
    `INSERT INTO otp_codes (phone_e164, code, expires_at, attempts) VALUES (?, ?, ?, 0)
     ON CONFLICT(phone_e164) DO UPDATE SET code = excluded.code, expires_at = excluded.expires_at, attempts = 0`,
  )
    .bind(e164, code, Date.now() + OTP_TTL_MS)
    .run();

  return c.json({ ok: true, ...(devCode ? { dev_code: devCode } : {}) });
});

app.post("/auth/verify-otp", async (c) => {
  const body = await c.req
    .json<{ phone?: string; code?: string; displayName?: string }>()
    .catch(() => ({}) as { phone?: string; code?: string; displayName?: string });
  const e164 = body.phone ? normalizePhone(body.phone) : null;
  if (!e164 || !body.code) return c.json({ error: "invalid_request" }, 400);

  const row = await c.env.DB.prepare(`SELECT code, expires_at, attempts FROM otp_codes WHERE phone_e164 = ?`)
    .bind(e164)
    .first<{ code: string; expires_at: number; attempts: number }>();

  if (!row || row.expires_at < Date.now()) return c.json({ error: "otp_expired" }, 400);
  if (row.attempts >= MAX_OTP_ATTEMPTS) return c.json({ error: "too_many_attempts" }, 429);
  if (row.code !== body.code) {
    await c.env.DB.prepare(`UPDATE otp_codes SET attempts = attempts + 1 WHERE phone_e164 = ?`).bind(e164).run();
    return c.json({ error: "wrong_code" }, 400);
  }
  await c.env.DB.prepare(`DELETE FROM otp_codes WHERE phone_e164 = ?`).bind(e164).run();

  // Provision (or log into) the Matrix account behind the scenes.
  const creds = await provisionMatrixUser(c.env, e164, body.displayName);

  const phoneHash = await sha256Hex(e164);
  await c.env.DB.prepare(
    `INSERT INTO users (phone_hash, phone_e164, matrix_user_id, display_name, created_at)
     VALUES (?, ?, ?, ?, ?)
     ON CONFLICT(phone_hash) DO UPDATE SET
       display_name = COALESCE(excluded.display_name, users.display_name)`,
  )
    .bind(phoneHash, e164, creds.userId, body.displayName ?? null, Date.now())
    .run();

  const session: SessionClaims = {
    sub: phoneHash,
    mxid: creds.userId,
    exp: Math.floor(Date.now() / 1000) + 30 * 24 * 3600,
  };
  const token = await signJwt(session, c.env.AUTH_JWT_SECRET);

  return c.json({
    token,
    phone: e164,
    matrixUserId: creds.userId,
    matrixAccessToken: creds.accessToken,
    matrixDeviceId: creds.deviceId,
    homeserverUrl: c.env.HOMESERVER_URL,
    homeserverName: c.env.HOMESERVER_NAME,
    livekitUrl: c.env.LIVEKIT_URL,
  });
});

// ---------- authenticated routes ----------

const sessionAuth: MiddlewareHandler<{ Bindings: Env; Variables: Variables }> = async (c, next) => {
  const header = c.req.header("Authorization") ?? "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : null;
  const claims = token ? await verifyJwt<SessionClaims>(token, c.env.AUTH_JWT_SECRET) : null;
  if (!claims) return c.json({ error: "unauthorized" }, 401);
  c.set("session", claims);
  await next();
};

/** 402s unless the user is dev-mode, comped (coupon), or actively subscribed. */
const subscriptionGate: MiddlewareHandler<{ Bindings: Env; Variables: Variables }> = async (
  c,
  next,
) => {
  const status = await billingStatusFor(c.env, c.get("session").sub);
  if (!status.active) return c.json({ error: "subscription_required" }, 402);
  await next();
};

app.use("/auth/me", sessionAuth);
app.use("/billing/status", sessionAuth);
app.use("/billing/redeem", sessionAuth);
app.use("/billing/checkout", sessionAuth);
// The paid surface: discovery and calls. Messaging itself is gated at
// signup (you can't get an account without OTP), not per-message.
app.use("/discovery/*", sessionAuth, subscriptionGate);
app.use("/calls/*", sessionAuth, subscriptionGate);

app.get("/auth/me", async (c) => {
  const s = c.get("session");
  const row = await c.env.DB.prepare(
    `SELECT phone_e164, matrix_user_id, display_name, created_at FROM users WHERE phone_hash = ?`,
  )
    .bind(s.sub)
    .first();
  if (!row) return c.json({ error: "not_found" }, 404);
  return c.json(row);
});

// ---------- billing ----------

app.get("/billing/status", async (c) => {
  return c.json(await billingStatusFor(c.env, c.get("session").sub));
});

/** Redeem a coupon code (COUPON_CODES secret) for a free ("comp") account. */
app.post("/billing/redeem", async (c) => {
  const { code } = await c.req.json<{ code?: string }>().catch(() => ({}) as { code?: string });
  if (!code || !isValidCoupon(c.env, code)) return c.json({ error: "invalid_coupon" }, 400);
  await c.env.DB.prepare(`UPDATE users SET plan = 'comp' WHERE phone_hash = ?`)
    .bind(c.get("session").sub)
    .run();
  return c.json({ active: true, plan: "comp" });
});

/** Start a Stripe Checkout subscription; client opens the returned URL. */
app.post("/billing/checkout", async (c) => {
  try {
    const url = await createCheckoutSession(c.env, c.get("session").sub);
    return c.json({ url });
  } catch (e) {
    console.error(`checkout failed: ${e}`);
    return c.json({ error: "checkout_unavailable" }, 503);
  }
});

/** Stripe webhook (signature-verified, NOT session-authed). */
app.post("/billing/webhook", async (c) => {
  const payload = await c.req.text();
  const ok = await verifyStripeSignature(c.env, payload, c.req.header("Stripe-Signature"));
  if (!ok) return c.json({ error: "bad_signature" }, 400);
  await applyStripeEvent(c.env, JSON.parse(payload));
  return c.json({ received: true });
});

// ---------- discovery ----------

/**
 * The ONLY contact-discovery path (WhatsApp-style "who in my address book is on the app").
 * Accepts sha256 hashes of E.164 numbers; returns only registered matches.
 * No endpoint anywhere lists users or searches by name.
 */
app.post("/discovery/contacts", async (c) => {
  const { hashes } = await c.req
    .json<{ hashes?: string[] }>()
    .catch(() => ({}) as { hashes?: string[] });
  if (!Array.isArray(hashes) || hashes.length === 0) return c.json({ matches: [] });
  if (hashes.length > 500) return c.json({ error: "too_many" }, 400);

  const clean = hashes.filter((h) => typeof h === "string" && /^[0-9a-f]{64}$/.test(h));
  if (clean.length === 0) return c.json({ matches: [] });

  // Daily per-user budget: phone-hash discovery is enumerable by construction,
  // so cap how much of the number space one account can probe.
  const limit = Number(c.env.DISCOVERY_DAILY_LIMIT ?? "2000");
  const day = new Date().toISOString().slice(0, 10);
  const me = c.get("session").sub;
  const used =
    (
      await c.env.DB.prepare(
        `SELECT hashes_used FROM discovery_usage WHERE phone_hash = ? AND day = ?`,
      )
        .bind(me, day)
        .first<{ hashes_used: number }>()
    )?.hashes_used ?? 0;
  if (used + clean.length > limit) return c.json({ error: "rate_limited" }, 429);
  await c.env.DB.prepare(
    `INSERT INTO discovery_usage (phone_hash, day, hashes_used) VALUES (?, ?, ?)
     ON CONFLICT(phone_hash, day) DO UPDATE SET hashes_used = hashes_used + excluded.hashes_used`,
  )
    .bind(me, day, clean.length)
    .run();

  const placeholders = clean.map(() => "?").join(",");
  const { results } = await c.env.DB.prepare(
    `SELECT phone_hash, matrix_user_id, display_name FROM users WHERE phone_hash IN (${placeholders})`,
  )
    .bind(...clean)
    .all<{ phone_hash: string; matrix_user_id: string; display_name: string | null }>();

  return c.json({
    matches: (results ?? []).map((r) => ({
      hash: r.phone_hash,
      matrixUserId: r.matrix_user_id,
      displayName: r.display_name,
    })),
  });
});

/** Mint a LiveKit token for a call scoped to a Matrix room. */
app.post("/calls/token", async (c) => {
  const s = c.get("session");
  const { roomId } = await c.req.json<{ roomId?: string }>().catch(() => ({}) as { roomId?: string });
  if (!roomId) return c.json({ error: "missing_room" }, 400);

  const callRoom = `call-${await sha256Hex(roomId)}`.slice(0, 40);
  const token = await livekitToken(c.env, s.mxid, callRoom);
  return c.json({ url: c.env.LIVEKIT_URL, room: callRoom, token });
});

export default app;
