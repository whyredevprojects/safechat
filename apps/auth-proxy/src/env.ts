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
}

export interface SessionClaims {
  sub: string; // phone_hash
  mxid: string;
  exp: number;
  [key: string]: unknown;
}
