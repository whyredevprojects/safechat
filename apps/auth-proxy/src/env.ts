export interface Env {
  DB: D1Database;
  HOMESERVER_URL: string;
  HOMESERVER_NAME: string;
  MATRIX_REGISTRATION_TOKEN: string;
  MATRIX_PASSWORD_PEPPER: string;
  AUTH_JWT_SECRET: string;
  LIVEKIT_URL: string;
  LIVEKIT_API_KEY: string;
  LIVEKIT_API_SECRET: string;
  DEV_MODE: string;
  BILLING_DISABLED: string;
  DISCOVERY_DAILY_LIMIT?: string;
  // Twilio — set via `wrangler secret put` in prod; absent in local dev.
  TWILIO_ACCOUNT_SID?: string;
  TWILIO_AUTH_TOKEN?: string;
  TWILIO_FROM_NUMBER?: string;
  // Stripe + coupons — secrets in prod, .dev.vars locally.
  STRIPE_SECRET_KEY?: string;
  STRIPE_PRICE_ID?: string;
  STRIPE_WEBHOOK_SECRET?: string;
  COUPON_CODES?: string; // comma-separated, e.g. "FAMILY2026,SHUL-BETA"
  BILLING_SUCCESS_URL?: string;
  BILLING_CANCEL_URL?: string;
}

export interface SessionClaims {
  sub: string; // phone_hash
  mxid: string;
  exp: number;
  [key: string]: unknown;
}
