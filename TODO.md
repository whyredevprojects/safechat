# TODO — near-term, before real users touch this

## 1. Billing — ✅ implemented (src/billing.ts, migration 0002); residuals

Subscription gate (402) on `/discovery` + `/calls`, coupon redemption
(`COUPON_CODES` secret → plan `comp`, app menu has the dialog), Stripe
Checkout + signature-verified webhooks mirroring status to D1. All
live-tested except the actual Stripe round-trip. Remaining:
- **Real Stripe account**: create a product/price, set
  `STRIPE_SECRET_KEY` / `STRIPE_PRICE_ID` / `STRIPE_WEBHOOK_SECRET` secrets,
  point a webhook at `POST /billing/webhook`, run one test-mode checkout.
- **Client paywall UX**: a 402 currently surfaces as a friendly error string;
  there's no "Subscribe" button calling `/billing/checkout` and opening the
  URL (url_launcher). Fine while everyone's on coupons.
- `customer.subscription.updated` matching relies on `stripe_customer` being
  set by the checkout webhook first — true for Checkout-created subs.

## 2. Quick hardening (cheap, do soon)

- **Android mic runtime permission** — calls work on Windows desktop today;
  Android needs a `permission_handler` request before `room.connect()`
  (manifest entries are already in place).
- **`flutter_secure_storage` instead of `shared_preferences`** for the Matrix
  access token + proxy JWT. Fine on a dev box, not on a real phone.
- **Real E.164 normalization** (libphonenumber) in the proxy — current
  normalizer is digits-only and trusts the caller's country code formatting.
  Mismatched normalization between two clients = discovery silently misses.

## 3. E2EE residuals (SDK migration + key backup are DONE — what's left)

The client runs on the `matrix` Dart SDK with vodozemac; DMs/groups are
Megolm-encrypted, and cross-signing + SSSS + online key backup are
bootstrapped automatically on fresh accounts (`lib/src/security.dart`):
recovery key shown once at first login, "Restore" banner on new devices,
silent same-machine restore via the locally stashed key. Remaining:
- **Recovery key belongs in platform secure storage** (currently
  shared_preferences, dev-grade — same item as the session token).
- **Device verification UX** — decide policy: silently trust own-account
  devices (WhatsApp-ish) vs. surface verification (Signal-ish). Self-signing
  of restored devices is attempted best-effort today.
- The headless bootstrap deliberately stalls (60s timeout → null) rather than
  wipe, on weird states (existing SSSS without cross-signing,
  `openExistingSsss`). If a user ever hits that, they need a real interactive
  flow — FluffyChat's bootstrap dialog is the reference.
- If a build ever fails on vodozemac's native step: it ships precompiled
  binaries via cargokit; a cargo/Rust error means the prebuilt fetch failed —
  install the Rust toolchain or pin flutter_vodozemac.
