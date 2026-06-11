import { Env } from "./env";

export interface SmsSender {
  /** Deliver the OTP. Returns the code IF it should be exposed to the client (dev only). */
  send(toE164: string, code: string): Promise<string | undefined>;
}

/** Local dev: log the code and hand it back in the API response. No SMS. */
class DevSmsSender implements SmsSender {
  async send(to: string, code: string): Promise<string> {
    console.log(`[OTP] ${to} -> ${code}`);
    return code;
  }
}

/**
 * Twilio Messages API. Credentials are server-side secrets — NEVER put these
 * in the Flutter app (any client-side Twilio package ships your auth token
 * inside the binary).
 */
class TwilioSmsSender implements SmsSender {
  constructor(
    private accountSid: string,
    private authToken: string,
    private from: string,
  ) {}

  async send(to: string, code: string): Promise<undefined> {
    const res = await fetch(
      `https://api.twilio.com/2010-04-01/Accounts/${this.accountSid}/Messages.json`,
      {
        method: "POST",
        headers: {
          Authorization: `Basic ${btoa(`${this.accountSid}:${this.authToken}`)}`,
          "Content-Type": "application/x-www-form-urlencoded",
        },
        body: new URLSearchParams({
          To: to,
          From: this.from,
          Body: `Your SafeChat code is ${code}. It expires in 5 minutes.`,
        }),
      },
    );
    if (!res.ok) {
      const text = await res.text();
      throw new Error(`Twilio send failed (${res.status}): ${text}`);
    }
    return undefined;
  }
}

export function smsSenderFor(env: Env): SmsSender {
  if (env.DEV_MODE === "true") return new DevSmsSender();
  const { TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN, TWILIO_FROM_NUMBER } = env;
  if (!TWILIO_ACCOUNT_SID || !TWILIO_AUTH_TOKEN || !TWILIO_FROM_NUMBER) {
    throw new Error(
      "DEV_MODE is off but Twilio is not configured. Set secrets: " +
        "TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN, TWILIO_FROM_NUMBER",
    );
  }
  return new TwilioSmsSender(TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN, TWILIO_FROM_NUMBER);
}
