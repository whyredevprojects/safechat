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
  // Twilio — set via `wrangler secret put` in prod; absent in local dev.
  TWILIO_ACCOUNT_SID?: string;
  TWILIO_AUTH_TOKEN?: string;
  TWILIO_FROM_NUMBER?: string;
}

export interface SessionClaims {
  sub: string; // phone_hash
  mxid: string;
  exp: number;
  [key: string]: unknown;
}
