import { Env } from "./env";
import { signJwt } from "./crypto";

/** Mint a LiveKit access token (HS256 JWT) for joining a call room. */
export async function livekitToken(env: Env, identity: string, room: string): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  return signJwt(
    {
      iss: env.LIVEKIT_API_KEY,
      sub: identity,
      jti: `${identity}-${now}`,
      nbf: now - 10,
      exp: now + 60 * 60,
      video: {
        room,
        roomJoin: true,
        canPublish: true,
        canSubscribe: true,
      },
    },
    env.LIVEKIT_API_SECRET,
  );
}
