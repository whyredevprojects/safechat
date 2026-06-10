# SafeChat

Privacy-first, WhatsApp-style messenger. Phone-number identity, no ads, no data mining, no public directory — discovery is by phone number or shared group only.

**Stack** (all local, $0 until you deploy):

| Piece | Tech | Where |
|---|---|---|
| Messaging backend | [continuwuity](https://continuwuity.org) Matrix homeserver (Rust, RocksDB) | Docker, port 8008 |
| Calls (SFU) | [LiveKit](https://livekit.io) | Docker, ports 7880–7882 |
| Auth / billing / discovery | Hono on Cloudflare Workers + D1 (SQLite locally, managed D1 in prod) | `wrangler dev`, port 8787 |
| Client | Flutter + `matrix` Dart SDK (E2EE via vodozemac, sqlite store) | `apps/client` |

The homeserver is a configured appliance, not code you maintain — and because everything speaks the standard Matrix client-server API, it's swappable (Synapse/Dendrite) without touching the client or proxy.

## Run it

Prereqs (already on this machine): Docker Desktop (running), Node 20+, Flutter.

### 1. Backend — one command

```powershell
npm run dev
```

That starts the containers, waits for the homeserver, bootstraps its first user (one-time per fresh database — continuwuity requires the first account to be created with a one-time token from its logs before the configured registration token activates), applies D1 migrations, and starts the auth-proxy on **http://localhost:8787**. Leave it running.

### 2. Client

```powershell
cd apps/client
flutter run -d windows
```

Onboard with any phone number — **dev mode shows the OTP code on screen** (no SMS sender wired locally). To chat with yourself: run a second instance (e.g. Android emulator) and onboard with a different number:

```powershell
flutter run -d emulator-5554 --dart-define=PROXY_URL=http://10.0.2.2:8787 --dart-define=HOMESERVER_URL=http://10.0.2.2:8008
```

Then from one device: ➕ → enter the other's phone number → chat.

## What works today

- Phone + OTP onboarding → Matrix account auto-provisioned behind the scenes (idempotent: same phone = same account)
- **End-to-end encrypted** 1:1 and group chats (Megolm via the `matrix` Dart SDK + vodozemac); DMs and groups are created with encryption on
- 1:1 chats via phone-number discovery (hashed lookup, the *only* discovery path — no name search, no public room directory, both locked down in `infra/continuwuity/continuwuity.toml`)
- Group chats (create from discovered contacts; invites auto-join, WhatsApp-style)
- Persistent local message history (sqlite), offline-tolerant sync, local echo, unread badges, session restore across restarts
- **Voice calls** — in-app call screen (`livekit_client`), ring/decline/hangup signaling over custom Matrix events, mic toggle. Proxy mints the LiveKit token. (Works on Windows desktop out of the box; Android additionally needs a runtime mic-permission flow — see TODO.md.)

## Honest gaps

Tracked in two files so decisions don't get re-litigated:

- **[TODO.md](TODO.md)** — near-term: the subscription-gate middleware design (billing seam), discovery rate-limiting, Android mic permission, secure storage, real phone normalization, cross-signing/key-backup UX.
- **[DEFERRED.md](DEFERRED.md)** — the full catalog with reasoning: E2EE residuals (cross-signing + key backup), Twilio/Stripe, push, media/receipts/typing, the locked Status design, federation, oversight keys, portable identity, k8s, prod checklist.

## Deploying later

- **Workers/D1**: `wrangler d1 create safechat-auth` → paste the id into `wrangler.toml` → `wrangler d1 migrations apply safechat-auth --remote` → set real secrets with `wrangler secret put` → `wrangler deploy`.
- **Homeserver + LiveKit**: same `infra/docker-compose.yml` on any VPS (Hetzner-class box is fine), TLS via a reverse proxy (Caddy/Traefik), real `server_name`, `allow_registration` stays token-gated, LiveKit gets real keys.
- The compose file maps 1:1 to Kubernetes manifests if/when that's ever justified; it isn't at community scale.

## Repo layout

```
infra/                  docker-compose: homeserver + LiveKit (+ configs)
apps/auth-proxy/        Cloudflare Worker: OTP auth, Matrix provisioning,
                        contact discovery, LiveKit tokens (Hono + D1)
apps/client/            Flutter app (WhatsApp-style UI, Matrix REST + sync loop)
scripts/dev.ps1         one-command backend bring-up
scripts/bootstrap-homeserver.ps1   first-user bootstrap (auto-run by dev.ps1)
```

## Useful commands

```powershell
npm run infra:up        # just the containers
npm run infra:reset     # nuke homeserver DB (re-bootstrap needed after)
npm run proxy:dev       # just the worker
cd apps/client; flutter test; flutter analyze
cd apps/auth-proxy; npm run typecheck
```
