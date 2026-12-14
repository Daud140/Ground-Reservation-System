# GroundZero G–J | 15 December 2026

## Verification
119 Flutter tests passed after fixing first-frame tour positioning. The two opt-in hosted customer and owner demo tests passed separately. Dart analysis was clean. All 12 Edge Function tests and the isolated database suite passed, including the payment count before and after webhook confirmation. ADB detected zero attached devices. Live payment processing, hosted schema rollout, release signing and physical-device rendering remain unverified.

## What changed
- The player shell claims the tour on entry. The database updates only an unseen customer profile, and user_flags exposes the result. Claiming on display means Skip counts. An offline claim leaves manual replay available and a later session may retry. Demo accounts and owners do not consume a player claim.
- Profile provides replay for players, recent alerts, and System, Light and Dark modes. An account-specific cache supports offline use. The server preference wins on a subsequent sign-in. Legacy screens still need a visual pass.
- Session creation uses the held amount, selected team and method. prepare_checkout locks the organiser's active hold before switching method. A session locks in the method. A pre-session failure permits retry, while an ambiguous outcome directs the payer to My Games. A rejected provider payment releases the hold under Phase E rules. A new attempt then needs a new hold.
- checkout_summary exposes the participant's share and aggregate counts. The current hold adds only the organiser. This is a summary, not independent collection from teammates. The organiser owes the full total.
- Android version 1.0.3+4. Release signing now expects GZ_UPLOAD_STORE (absolute path outside Git), GZ_UPLOAD_ALIAS, GZ_UPLOAD_STORE_PASSWORD and GZ_UPLOAD_KEY_PASSWORD from a protected build environment. No debug fallback.

## Checkout endpoints
1. Authenticated POST create-payment-session with booking_id, provider, idempotency_key and optional fixed return link. The function checks the booking owner, status and deadline, then reuses the original provider reference for a matching retry. Only client-facing payment fields, checkout URL and hold expiry are returned.
2. A wallet posts to payment-webhook. The handler validates the provider signature and amount. The database processes duplicate events once and routes late settlement to refund review. Online success requires both a succeeded payment and a confirmed booking. A deep link never confirms payment. Cash at venue sends a request for owner approval.
3. Card is unavailable pending a processor. Use a hosted checkout with a signed callback, unique transaction reference and amount/currency verification. Extend the hold method allowlist and callback adapter together. Keep card details outside Flutter and Supabase.

## YOU MUST DO THIS before release
- Back up the target project, reconcile the legacy database and migration history in staging, then apply pending migrations in order including 20261215000002_tour_checkout.sql. Deploy the matching create-payment-session and payment-webhook functions. Check authenticated profile reads and notifications, and verify two devices only show one tour.
- Wallet URLs currently point at test services. Complete merchant onboarding, production adapters and real sandbox callback tests for each method. Verify refund operations and venue approval. Do not accept live funds yet.
- Test light and dark themes, large text, screen readers, navigation, denied permissions, network loss, relaunch, QR check-in, and simultaneous bookings on physical Android devices. Confirm production maps and attribution. Check Play application ID, signing identity and version code against the existing listing.
- Run flutter analyze, flutter test --no-pub, node tools/phase-b-db.mjs and the Edge Function tests. Verify the release signature and install the candidate using an authorised test device. The following commands are for later approval only.

```powershell
flutter build apk --release
apksigner verify --verbose build/app/outputs/flutter-apk/app-release.apk
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

## Phase 4 publication after approval
Use a clean frontend checkout with the correct frontend origin. The current workspace has mixed staged work and backend history. Do not publish that index. Apply only reviewed frontend changes onto the clean branch, including their dependencies. Use a separate private backend review for migrations and functions.

```powershell
git status --short
git remote
git fetch origin
git switch -c codex/phase-4 origin/main
# Apply the reviewed frontend patch here, then run the checks above.
git add -p -- lib test pubspec.yaml android/app/build.gradle.kts
# Include reviewed new files explicitly if absent from the target branch.
git add -- lib/features/customer/screens/player_tour.dart test/phase_ghij_test.dart
git diff --cached --check
git diff --cached --stat
git diff --cached
git commit -m "Phase 4 player tour, held checkout and appearance"
git push -u origin codex/phase-4
```

Review every staged hunk locally. Exclude private configuration, credentials, signing material, database exports, build output and logs. Open a draft PR and require team review before merging.
