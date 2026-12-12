# ground_zero

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Production Release Builds (Obfuscated)

Always obfuscate Dart symbols and split debug info for production APK/AAB releases:

```powershell
flutter build apk --release --obfuscate --split-debug-info=build/debug-info --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLISHABLE_OR_ANON_KEY
```

Keep `build/debug-info/` private for crash symbolication (do not commit it).

## Supabase Auth Security Dashboard Settings
1. **Authentication → Providers → Email:** Enable minimum 8-character strong passwords and **Leaked Password Protection** (HaveIBeenPwned).
2. **Authentication → Rate Limits:** Set OTP/email rate limits (e.g., 1 email per 60 seconds).
3. **Authentication → Multi-Factor Authentication:** Enable **TOTP (Authenticator App)** for Ground Owners and Admins.
4. **Edge Function Secrets & Deployment:**
   - Set `QR_HMAC_SECRET`, `JAZZCASH_MERCHANT_ID`, `JAZZCASH_PASSWORD`, `JAZZCASH_INTEGRITY_SALT`, `EASYPAISA_STORE_ID`, and `EASYPAISA_HASH_KEY` in Supabase secrets. Never place them in Flutter code.
   - Deploy `payment-webhook` **without JWT verification** (`--no-verify-jwt`), because JazzCash and EasyPaisa servers call it directly without a Supabase user JWT:
     ```powershell
     supabase functions deploy create-payment-session
     supabase functions deploy payment-webhook --no-verify-jwt
     ```
