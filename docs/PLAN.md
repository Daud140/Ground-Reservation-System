# Phase 3 Security Review & Hardening Plan

## Checklist
1. Document `payment-webhook --no-verify-jwt` in `README.md` and manual steps.
2. Implement provider-specific signature verification:
   - JazzCash: `pp_SecureHash = HMAC-SHA256(JAZZCASH_INTEGRITY_SALT, sorted non-empty pp_ values joined with '&' prefixed by salt)` (constant-time compare).
   - EasyPaisa: `HMAC-SHA256` / AES-128-ECB/SHA-256 documented `encryptedHashRequest` / `hashKey` verification (constant-time compare).
   - Add `JAZZCASH_MERCHANT_ID`, `JAZZCASH_PASSWORD`, `EASYPAISA_STORE_ID`, `EASYPAISA_HASH_KEY` secrets; remove generic `x-webhook-signature`.
3. Reject webhook with HTTP 400 if paid amount or currency differs from `payments.amount` / `payments.currency`.
4. Add `UNIQUE` constraint on `payments.provider_ref` and `'refund_required'` to `payments.status` in a NEW migration (`20261211000001_payment_hardening.sql`), plus an atomic `process_payment_webhook` PostgreSQL RPC using `UPDATE ... WHERE status <> 'succeeded' RETURNING` + `SELECT ... FOR UPDATE`.
5. In `process_payment_webhook` / `payment-webhook`, catch `exclusion_violation` (`23P01`) when confirming a late payment after hold expiry/slot taken, set `payments.status = 'refund_required'`, keep `bookings.status = 'expired'`, write an `audit_logs` entry, and return HTTP 200 `{ ok: true, refund_required: true }` (never 500).
6. Verify Pay at Venue keeps `bookings.status = 'pending'` and `hold_expires_at = NULL` with no auto-confirm.
7. Update Flutter client (`SupabasePaymentRepository` + `SlotBookingScreen`): open hosted checkout URL via `url_launcher`, poll server-side payment/booking status every 3s for up to 2 min, and never let the client set booking status to `confirmed`.
8. Add Deno tests (`supabase/functions/tests/payment_functions_test.ts`) covering all 7 required scenarios.
9. Re-run `flutter analyze`, `flutter test`, Deno tests, and check `pgTAP` availability.
