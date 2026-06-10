# TODO — near-term, before real users touch this

## 1. Subscription-gate middleware (the billing seam)

**What's missing:** the design guide (Prompt 4) calls for a subscription check on
`/calls/token` and `/discovery/contacts`. Right now those routes require a valid
session JWT but treat every verified phone as entitled — there is no billing seam
at all.

**The design to implement** (deliberately an adapter, so wiring Stripe later
changes one file and zero routes):

```ts
// apps/auth-proxy/src/billing.ts
interface BillingProvider {
  isActive(phoneHash: string): Promise<boolean>;
}
class DevBilling implements BillingProvider {        // BILLING_DISABLED=true
  isActive() { return Promise.resolve(true); }
}
class StripeBilling implements BillingProvider {     // later
  // look up stripe_customer on the users row -> subscription status,
  // cache result in the session JWT or D1 with a short TTL so you're not
  // hitting Stripe per request.
}
```

A `subscriptionGate` middleware runs *after* `sessionAuth`, picks the provider
off env, and 402s when inactive. The `users.stripe_customer` column already
exists in the D1 schema, so no migration needed for the Stripe step — only the
webhook handler (`checkout.session.completed`, `customer.subscription.deleted`)
which writes the customer id / status.

**Order of work:** middleware + DevBilling now (an hour, makes the seam real) →
Stripe provider + webhooks when actually charging (see DEFERRED.md).

## 2. Quick hardening (cheap, do soon)

- **Discovery rate-limiting** — see DEFERRED.md for the design; the endpoint is
  enumerable by construction, auth-gating alone isn't enough for prod.
- **Android mic runtime permission** — calls work on Windows desktop today;
  Android needs a `permission_handler` request before `room.connect()`
  (manifest entries are already in place).
- **`flutter_secure_storage` instead of `shared_preferences`** for the Matrix
  access token + proxy JWT. Fine on a dev box, not on a real phone.
- **Real E.164 normalization** (libphonenumber) in the proxy — current
  normalizer is digits-only and trusts the caller's country code formatting.
  Mismatched normalization between two clients = discovery silently misses.

## 3. E2EE residuals (SDK migration is DONE — these are what's left)

The client now runs on the `matrix` Dart SDK with vodozemac; DMs and groups are
Megolm-encrypted. Remaining:
- **Cross-signing + key backup bootstrap** — without it, a brand-new device
  can't decrypt old history (live messages work). The SDK exposes
  `client.encryption.bootstrap`; needs a small recovery-key UX (show once,
  confirm saved), WhatsApp-PIN-equivalent moment.
- **Device verification UX** — decide policy: silently trust own-account
  devices (WhatsApp-ish) vs. surface verification (Signal-ish).
- If a build ever fails on vodozemac's native step: it ships precompiled
  binaries via cargokit; a cargo/Rust error means the prebuilt fetch failed —
  install the Rust toolchain or pin flutter_vodozemac.
