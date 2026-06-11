# CHECKLIST — original design vs. what exists

✅ done · 🟡 half / works-with-caveat · ❌ not started
(Details for every 🟡/❌ live in [TODO.md](TODO.md) / [DEFERRED.md](DEFERRED.md).)

## Already built (verified locally)

- ✅ **continuwuity Matrix homeserver in Docker** — running, smoke-tested; first-user bootstrap scripted (a quirk the original guide didn't know about)
- ✅ **LiveKit SFU in Docker** — dev keys, token mint verified
- ✅ **WhatsApp-style discovery lockdown** — no public room directory, no name search; config baked into `continuwuity.toml`
- ✅ **Auth proxy (Hono on Workers)** — `request-otp`, `verify-otp`, `me`, `discovery/contacts`, `calls/token`
- ✅ **Phone → Matrix provisioning** — deterministic hashed username, idempotent (same phone = same account), token issued behind the scenes
- ✅ **Hashed contact discovery** — the only discovery path, exactly per the guide's Prompt 3
- ✅ **D1 instead of local Postgres** — deliberate upgrade: same code path dev and prod, one less container
- ✅ **Flutter onboarding** — phone → OTP → name; dev mode shows the code (no SMS yet)
- ✅ **matrix Dart SDK + E2EE** — Megolm on all DMs/groups, vodozemac, sqlite store; Windows build verified
- ✅ **1:1 chats, group chats, auto-join invites** — WhatsApp-style UI, local echo, unread badges
- ✅ **History survives restart / relogin** — sqlite store + key backup
- ✅ **Cross-signing + online key backup** — recovery key shown once; new device restores old history via banner ("Drive backup" parity, done the Matrix way)
- ✅ **Voice calls** — in-app call screen, ring/decline/hangup over custom Matrix events, mic toggle, proxy-minted LiveKit tokens
- 🟡 **Two-device smoke loop** — backend loop (OTP→provision→discovery→DM→message→call token) executed and passing via API; the full two-*emulator* loop incl. live audio and history restore needs a human run; no committed test harness (guide Prompt 8)
- 🟡 **Group calls** — same LiveKit room is derived per Matrix room, so group members *can* join; ring UX designed for 1:1

## V1 — before first real users (mostly TODO.md)

- ✅ **Subscription gate middleware** — `/discovery` + `/calls` 402 unless dev-mode, comped, or subscribed; live-tested
- ✅ **Coupon codes** — `COUPON_CODES` secret (comma-separated); redeem via app menu → plan `comp` (free); live-tested
- 🟡 **Stripe billing** — Checkout session + signature-verified webhooks mirroring status to D1; code-complete, needs a real Stripe account (price id + webhook secret) to fire end-to-end
- 🟡 **Twilio SMS OTP** — integrated (Messages API, server-side, 60s resend throttle, friendly client errors); flip `DEV_MODE=false` + add your Twilio creds (`.dev.vars` locally / `wrangler secret put` in prod). Not yet fired against a real Twilio account
- ✅ **Discovery rate-limiting** — per-user daily hash budget (default 2000/day, `DISCOVERY_DAILY_LIMIT`) on top of auth + subscription + 500/req cap; live-tested
- 🟡 **Secure storage** — session token + recovery key in `shared_preferences`; should be platform secure storage
- 🟡 **Calls on Android** — manifest permissions in place; runtime mic-permission prompt missing (Windows works)
- 🟡 **Phone normalization** — digits-only E.164; needs libphonenumber or discovery silently misses on formatting
- 🟡 **Device verification UX** — restored devices self-sign best-effort; no policy/UI decided
- ❌ **Push notifications** — messages arrive only while app is open; needs Sygnal/FCM/APNs (deploy-phase)
- ❌ **Prod deploy** — VPS + TLS + real server_name, real LiveKit keys + TURN, `wrangler d1 create` + secrets, pinned image tag, backups of the phone→MXID table

## V2 — quality of life

- ❌ **Media messages** (images/audio/files) — `room.sendFileEvent`, cheap post-SDK
- 🟡 **Read receipts** — read marker is set on chat open; no "seen" ticks UI
- ❌ **Typing indicators** — `room.setTyping`, UI only
- ❌ **Video calls** — same LiveKit room/SDK; add a camera track + UI (architected as a flag, per plan)
- ❌ **Address-book sync** — discovery is manual phone entry; bulk contact upload (hashed) was always the design, needs contacts permission flow
- ❌ **Disappearing messages** — mentioned in planning, never designed

## V3 — product features (designs locked in DEFERRED.md)

- ❌ **Status (24h, mutual-contacts)** — full design captured: opt-in toggle gates whether contact edges are stored at all, per-user encrypted status room, cron expiry
- ❌ **Profile avatars / richer profiles** — SDK supports; UI never built
- ❌ **AI features** — Workers AI is in the stack when wanted; explicitly not before traction

## V4 — community-server vision

- ❌ **Federation between community servers** — flip `allow_federation` + policy knobs (external messaging/groups); needs real domains first
- ❌ **Oversight / escrow keys (community variant)** — consent-based, quorum-gated, separate app; threat model + disclosure UX before any code
- ❌ **Metadata-level oversight** — lighter middle ground; mostly homeserver-admin-visible already
- ❌ **Portable identity / server migration** — genuine design project; "hire help" tier
