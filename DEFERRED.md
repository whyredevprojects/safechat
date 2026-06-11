# DEFERRED — consciously not built yet, with the reasoning captured

Ordered roughly by when they should land. Near-term actionable items live in
[TODO.md](TODO.md); this file is the full catalog so no decision gets re-litigated
from scratch.

## E2EE — ✅ migrated to the `matrix` Dart SDK (2026-06-10); residuals remain

The hand-rolled REST client is gone. The client now runs on `matrix` ^7.2 with
vodozemac (Rust crypto, prebuilt via cargokit) and a sqlite store
(`sqflite_common_ffi` + `sqlite3_flutter_libs`, one DB file per account).
DMs (`startDirectChat`) and groups (`createGroupChat`) are created with
`enableEncryption: true`. Timelines, local echo, send queueing, and gappy-sync
handling all come from the SDK now; `ChatStore` shrank to a thin layer (room
list notifications, contacts, call signaling, discovery).

**Cross-signing + online key backup: ✅ done** (`lib/src/security.dart`) — a
headless driver for the SDK's Bootstrap state machine runs on fresh accounts
after first sync; the recovery key is shown once (Home dialog) and stashed in
prefs for same-machine restores; new devices get a "Restore encrypted history"
banner that unlocks SSSS + key backup from the pasted key.

**Residuals (see TODO.md):** recovery key → secure storage, device
verification UX policy, interactive bootstrap flow for edge states the
headless driver deliberately stalls on.

## Discovery rate-limiting

Phone-hash discovery is enumerable by construction (~10^10 number space; hashes
don't help against an attacker who can hash candidate numbers). Mitigation is
operational, same tradeoff Signal/WhatsApp live with:
- Authenticated + subscription-active session required (auth half exists).
- Hard per-user rate limit, e.g. N hashes/day with burst allowance — a D1
  counter table or Durable Object.
- Alert on outliers.
Do before any real deployment.

## Billing: Stripe (Twilio SMS is ✅ done)

- **Twilio: done** (`auth-proxy/src/sms.ts`) — pluggable `SmsSender`, Twilio
  Messages API when `DEV_MODE=false` + the three `TWILIO_*` secrets are set,
  60s resend throttle. Codes are only returned in the response in dev mode.
  Consider Twilio Verify later if deliverability/intl compliance becomes a
  problem (it replaces our stored codes entirely).
- Stripe: see TODO.md for the adapter design (`BillingProvider`). Webhooks
  update `users.stripe_customer` + status; gate `/calls/token` and
  `/discovery/contacts`.

## Push notifications

No background delivery — messages arrive only while the app runs its sync loop.
Matrix's answer is a push gateway (Sygnal or the SDK-friendly UnifiedPush/FCM
routes). Needs FCM/APNs accounts, so it's inherently a deploy-phase item.

## Media messages, read receipts, typing indicators

Standard Matrix features, now cheap since the SDK migration landed:
`room.sendFileEvent` for media, `room.setTyping`, receipts largely automatic
(`setReadMarker` is already called when opening a chat). Mostly UI work.

## Status (WhatsApp-style, opt-in) — design locked, do not build yet

Decision from the planning sessions: exact WhatsApp mutual-contact rule,
accepting a stored contact graph, **with the toggle gating whether edges are
stored at all** (not just post visibility):
- **ON** — proxy persists directed contact edges among registered users
  (resolved MXIDs; hashes of non-users are discarded post-lookup).
- **OFF** — purge edges, delete the status room + live posts, out in both
  directions.
- Delivery: per-user (Megolm once E2EE lands) status room, membership =
  mutual contacts with Status ON, reconciled on edge changes; member removal
  rotates the session.
- Expiry: Cloudflare cron Worker redacts >24h events + purges media; clients
  filter by timestamp regardless.
- Toggle state in Matrix account data (`app.safechat.status_enabled`); proxy is
  the enforcement point.
- Gotchas already identified: contact uploads must refresh periodically while
  ON (else mutuality goes stale), and toggling OFF must fan-out-remove the user
  from every poster's status room, not just their own.

## Federation between community servers

Native to Matrix: flip `allow_federation`, then the policy knobs
(ALLOW_EXTERNAL_MESSAGING / ALLOW_EXTERNAL_GROUPS from the planning docs) map to
federation allow/deny lists + room-creation rules. Needs real server_name + TLS
first. Keep the public-room-directory lockdown un-federated.

## Oversight / escrow keys (community variant)

Deliberate weakening of E2EE — only defensible as consent-based, prominently
disclosed, quorum-gated. Threat model + disclosure UX must be designed before
any code. Keep out of the base app entirely. Metadata-level visibility (group
names/membership, no content) is the lighter middle ground and is mostly already
homeserver-admin-visible in Matrix.

## Portable identity / server migration

Real design project (Matrix has no painless account portability either).
Correctly slated for "when it's big enough to hire help."

## Kubernetes

Compose covers local dev and a single-VPS deploy identically. The compose file
maps 1:1 to k8s manifests if scale ever justifies it; at community scale it
won't.

## Prod deploy checklist (when the time comes)

Real `server_name` + TLS reverse proxy (Caddy/Traefik) → real LiveKit keys +
`use_external_ip: true` + TURN → `wrangler d1 create` + real `database_id` +
`wrangler secret put` for all secrets → registration stays token-gated, rotate
the token → D1 + homeserver-volume backups (the phone→MXID table is the
crown jewel) → pin the continuwuity image tag (it's `:latest` right now; pin and
bump deliberately, re-run `scripts/bootstrap-homeserver.ps1` only on fresh DBs).
