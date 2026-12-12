# GroundZero demo sessions

On Log In, choose **Try demo as Customer** or **Try demo as Arena Owner**. Check the corresponding home, sample bookings and demo banner. Exit demo clears the local session. Checkout is a simulation.

## Provisioning

The hosted project uses two existing confirmed email accounts. The demo migration repairs those specific identities and restricts them. For a fresh installation create confirmed users through the Supabase dashboard or trusted server Admin API. Use fictitious data and ordinary customer and owner profiles only. Never put a service key in Flutter. Match the generated UUIDs across the seed, policies, auth trigger, tests, Flutter model and payment function before enabling public login. Seed sample grounds, reviews and bookings under those identities.

Assume anyone can extract demo passwords from the APK. Never reuse them. Keep production payments disabled for these IDs. Apply the database restrictions before publishing credentials. Use a scheduled nightly job to refresh sample dates and restore only explicitly allowlisted fixture IDs. Never delete all bookings by owner because real customers may also have bookings at those grounds.

## Verification

- Run `flutter test --no-pub --dart-define=TEST_LIVE_DEMOS=true` for the offline widget suite and hosted tests. The hosted tests open and sign out of both public demo sessions.
- Run `supabase/tests/demo_sessions.sql` in a trusted SQL session to check database protections in a transaction that rolls back.
- For the local Hive alternative run `flutter run --dart-define=SUPABASE_URL= --dart-define=SUPABASE_ANON_KEY=`.
