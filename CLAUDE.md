# SafeChat — context for Claude Code

> **Keep this file updated as development progresses.** When you add a feature,
> hit a new quirk, or change a convention, record it here (and keep
> CHECKLIST.md / TODO.md / DEFERRED.md in sync — that triple is the roadmap;
> this file is the how-to).

## What this is

Privacy-first WhatsApp-style messenger for community use. Phone-number
identity, E2EE, no ads/data-mining, walled-garden discovery (phone number or
shared group ONLY — never add name search or a public directory; that's a
product invariant, not a missing feature).

## Architecture (three deployables + infra)

- `infra/` — docker compose: **continuwuity** (Matrix homeserver, :8008) +
  **LiveKit** (SFU, :7880-7882). The homeserver is a configured appliance;
  we never touch its Rust. Everything speaks standard Matrix client-server
  API, so the homeserver is swappable.
- `apps/auth-proxy/` — Cloudflare Worker (Hono + D1, :8787). OTP auth
  (Twilio in prod, dev returns the code), idempotent phone→Matrix
  provisioning (peppered-hash usernames), hashed contact discovery with a
  daily budget, billing (coupon comp / Stripe subscription, mirrored to D1 by
  webhooks), LiveKit token minting. JWTs are hand-rolled HS256 (src/crypto.ts).
- `apps/client/` — Flutter. **matrix Dart SDK** (^7.2) + vodozemac (E2EE) +
  sqlite (one file per account, `lib/src/matrix_client.dart`). `ChatStore` is
  a thin ChangeNotifier over the SDK `Client`. Call signaling = custom
  `app.safechat.call` events (invite/hangup, 45s freshness). Crypto identity
  bootstrap (SSSS/cross-signing/key backup) is headless in
  `lib/src/security.dart`; recovery key shown once via Home dialog.

## Daily commands

```powershell
npm run dev                                  # containers + bootstrap + migrations + wrangler dev
cd apps/client; flutter run -d windows       # the app
cd apps/client; flutter analyze; flutter test
cd apps/auth-proxy; npm run typecheck
npm run infra:reset                          # nuke homeserver volume (re-bootstrap needed)
```

Android emulator needs `--dart-define=PROXY_URL=http://10.0.2.2:8787
--dart-define=HOMESERVER_URL=http://10.0.2.2:8008
--dart-define=LIVEKIT_URL=ws://10.0.2.2:7880`.

## Hard-won quirks (do not rediscover these)

- **continuwuity first-user bootstrap**: the configured `registration_token`
  is inert until a first account is created with a one-time token printed in
  container logs. `scripts/bootstrap-homeserver.ps1` automates it and is
  idempotent (verifies via admin login). Needed after every volume wipe.
- **Docker Desktop restarts kill the stack** (other projects' compose stacks
  run on this machine). If the worker logs `internal error ... remote: true`
  on Matrix calls, the homeserver container is down: `npm run infra:up`.
- **wrangler dev dies on wrangler.toml edits** — restart it, hot reload only
  covers src/.
- matrix SDK exports its own `Contact` — import with `hide Contact`.
- The SDK 7.2.2 does NOT have `initCryptoIdentity`/`getCryptoIdentityState`
  (docs are ahead of the release); we drive `encryption.bootstrap` ourselves.
- **PowerShell 5.1 land**: no `&&`; `.ps1` files must stay pure ASCII (no
  em-dashes — they get read as ANSI and break parsing); git commit messages
  go via `git commit -F <file>` written with BOM-less UTF8
  (`[IO.File]::WriteAllText` — `Set-Content -Encoding utf8` adds a BOM that
  leaks into the subject).
- D1 is used in BOTH dev (miniflare sqlite) and prod — no Postgres anywhere,
  no repository abstraction needed.
- OTP resend throttle derives "sent at" from `expires_at - TTL` — no extra
  column.

## Conventions

- Worker: strict TS, no SDK deps (Stripe/Twilio via plain fetch). Secrets via
  `wrangler secret put` / `.dev.vars` (gitignored) — never in wrangler.toml
  vars or the Flutter app.
- Client: provider + ChangeNotifier, no codegen. Screens get the store via
  `ChangeNotifierProvider.value` when pushed.
- Discovery is hash-only (`sha256(E.164)`), authenticated, subscription-gated,
  daily-budgeted. Never weaken any of those four.
- Commit at sensible checkpoints (feature complete + verified), message via
  `-F` file, co-author trailer included.

## Current state / roadmap

See **CHECKLIST.md** (original design vs. reality, by version), **TODO.md**
(near-term), **DEFERRED.md** (everything parked, with locked designs — e.g.
Status). Backend flows are smoke-tested via curl scripts in the transcript;
there is no committed integration-test harness yet.
