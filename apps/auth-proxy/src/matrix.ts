import { Env } from "./env";
import { sha256Hex, hmacSha256, toHex } from "./crypto";

export interface MatrixCredentials {
  userId: string;
  accessToken: string;
  deviceId: string;
}

/**
 * Deterministic localpart from the phone number (peppered hash, never the raw number).
 * Same phone always resolves to the same Matrix account — idempotent provisioning.
 */
export async function deriveUsername(phone: string, env: Env): Promise<string> {
  const h = await sha256Hex(`user:${env.MATRIX_PASSWORD_PEPPER}:${phone}`);
  return `u${h.slice(0, 16)}`;
}

async function derivePassword(phone: string, env: Env): Promise<string> {
  return toHex(await hmacSha256(env.MATRIX_PASSWORD_PEPPER, `pass:${phone}`));
}

async function matrixFetch(env: Env, path: string, init?: RequestInit): Promise<Response> {
  return fetch(`${env.HOMESERVER_URL}${path}`, {
    ...init,
    headers: { "Content-Type": "application/json", ...(init?.headers ?? {}) },
  });
}

async function login(env: Env, username: string, password: string): Promise<MatrixCredentials | null> {
  const res = await matrixFetch(env, "/_matrix/client/v3/login", {
    method: "POST",
    body: JSON.stringify({
      type: "m.login.password",
      identifier: { type: "m.id.user", user: username },
      password,
      initial_device_display_name: "SafeChat",
    }),
  });
  if (!res.ok) return null;
  const j = (await res.json()) as { user_id: string; access_token: string; device_id: string };
  return { userId: j.user_id, accessToken: j.access_token, deviceId: j.device_id };
}

async function register(env: Env, username: string, password: string): Promise<MatrixCredentials> {
  const body = { username, password, initial_device_display_name: "SafeChat" };

  // Step 1: kick off UIA — expect 401 with a session id and required stages.
  let res = await matrixFetch(env, "/_matrix/client/v3/register", {
    method: "POST",
    body: JSON.stringify(body),
  });

  for (let i = 0; i < 3 && res.status === 401; i++) {
    const uia = (await res.json()) as {
      session?: string;
      completed?: string[];
      flows?: { stages: string[] }[];
    };
    const completed = uia.completed ?? [];
    const stages = uia.flows?.[0]?.stages ?? [];
    const next = stages.find((s) => !completed.includes(s));

    let auth: Record<string, unknown>;
    if (next === "m.login.registration_token") {
      auth = { type: next, token: env.MATRIX_REGISTRATION_TOKEN, session: uia.session };
    } else if (next === "m.login.dummy" || next === undefined) {
      auth = { type: "m.login.dummy", session: uia.session };
    } else {
      throw new Error(`Unsupported registration stage: ${next}`);
    }

    res = await matrixFetch(env, "/_matrix/client/v3/register", {
      method: "POST",
      body: JSON.stringify({ ...body, auth }),
    });
  }

  if (!res.ok) {
    const text = await res.text();
    throw new Error(`Matrix registration failed (${res.status}): ${text}`);
  }
  const j = (await res.json()) as { user_id: string; access_token: string; device_id: string };
  return { userId: j.user_id, accessToken: j.access_token, deviceId: j.device_id };
}

/**
 * Register-or-login for a verified phone. Returns fresh credentials either way.
 * The proxy never stores the Matrix access token — the client keeps it.
 */
export async function provisionMatrixUser(
  env: Env,
  phone: string,
  displayName?: string,
): Promise<MatrixCredentials> {
  const username = await deriveUsername(phone, env);
  const password = await derivePassword(phone, env);

  let creds = await login(env, username, password);
  let isNew = false;
  if (!creds) {
    creds = await register(env, username, password);
    isNew = true;
  }

  if (displayName) {
    // Best-effort; a failed displayname set shouldn't fail onboarding.
    await matrixFetch(env, `/_matrix/client/v3/profile/${encodeURIComponent(creds.userId)}/displayname`, {
      method: "PUT",
      headers: { Authorization: `Bearer ${creds.accessToken}` },
      body: JSON.stringify({ displayname: displayName }),
    }).catch(() => undefined);
  } else if (isNew) {
    console.log(`Provisioned new Matrix account ${creds.userId}`);
  }

  return creds;
}
