-- plan: 'none' (default), 'comp' (coupon-redeemed, free), 'paid' (Stripe)
ALTER TABLE users ADD COLUMN plan TEXT NOT NULL DEFAULT 'none';
-- Stripe subscription status mirror (active/trialing/past_due/canceled/...),
-- updated by webhooks only — no per-request Stripe calls.
ALTER TABLE users ADD COLUMN sub_status TEXT;

-- Per-user daily discovery budget (anti-enumeration).
CREATE TABLE IF NOT EXISTS discovery_usage (
  phone_hash   TEXT NOT NULL,
  day          TEXT NOT NULL,   -- YYYY-MM-DD (UTC)
  hashes_used  INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (phone_hash, day)
);
