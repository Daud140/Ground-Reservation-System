# GroundZero — Phase 0 Codebase & Database Audit

**Scope:** Read-only audit of `lib/`, `supabase/migrations/`, and `test/`. No code was modified during this phase.

---

## 1. Security Weaknesses

| Severity | Area | Finding & Location |
| :--- | :--- | :--- |
| **Critical** | **Session Persistence** | `SupabaseConfig.init()` (`lib/core/config/supabase_config.dart`) uses `supabase_flutter`'s default `SharedPreferences` local storage rather than encrypted `flutter_secure_storage`. |
| **Critical** | **QR Match Pass Forgery** | `SlotBookingScreen` (`lib/features/booking/screens/slot_booking_screen.dart:89`) and `supabase/migrations/20261207000001_initial_schema.sql:299` generate an unsigned `qr_code_data` string (`GROUNDZERO-<code >-<groundId>-<date>`). Any user can forge a QR code, and there is no owner check-in scanner or `checked_in` state to prevent reuse. |
| **Critical** | **Privilege / Demo Role Switch** | `CustomerProfileScreen` (`lib/features/customer/screens/customer_profile_screen.dart:141-147`) exposes a **"Switch to Ground Owner Mode"** banner that calls `quickDemoLogin(UserRole.owner)`, which signs into `owner@groundzero.sport` even in non-demo builds. |
| **High** | **No Overlap Exclusion / Fixed Text Slots** | `bookings` (`20261207000001_initial_schema.sql:92-112, 134-136`) uses text `time_slot` and `booking_date` with a partial unique index instead of `court_id`, `starts_at timestamptz`, `ends_at timestamptz`, and a GiST exclusion constraint (`EXCLUDE USING gist`). Overlapping custom durations (e.g., 60 vs 90 min) cannot be prevented. |
| **High** | **No Hold Expiration on Unpaid Bookings** | `create_booking` (`20261207000001_initial_schema.sql:225-330`) has no `hold_expires_at` or scheduled `pg_cron` job to expire unpaid `pending` holds, allowing slot-hoarding DoS. |
| **High** | **Owner Booking Data Leakage (Client)** | `OwnerDashboardScreen` (`lib/features/owner/screens/owner_dashboard_screen.dart:35`) filters with `b.ownerId == ownerId || (user?.isOwner ?? true)`, which displays bookings belonging to other owners in offline/mock mode. |
| **High** | **Unrestricted Review Insertion** | `reviews_insert_own` (`20261207000002_rls_policies.sql:117-120`) allows any authenticated user to review any ground without verifying a `completed` booking or limiting to one review per booking. |
| **High** | **Permissive Storage Upload Policy** | `ground_images_storage_owner_upload` (`20261207000003_storage_buckets.sql:48-56`) allows any `owner` to upload into `ground-images` without verifying ownership of the target `<groundId>` folder, MIME type (`jpeg/png/webp`), or max size (`5 MB`). Client uploads do not strip EXIF metadata or compress images. |
| **Medium** | **Missing Admin Moderation & Audit Trail** | `profiles.role` (`20261207000001_initial_schema.sql:18`) only allows `('customer', 'owner')`. `grounds` lacks a moderation `status` (`pending_review`, `approved`, `suspended`), and there are no `reports` or `audit_logs` tables. |
| **Medium** | **Client-Side Exception Formatting** | Multiple screens (`slot_booking_screen.dart:102`, `login_screen.dart:153`, `owner_ground_management_screen.dart:100`) display `e.toString().replaceFirst('Exception: ', '')` directly in `SnackBar`s without a centralized error mapper, risking raw Postgrest/Auth details leaking to users. |
| **Medium** | **No GroundBot Prompt-Injection / Rate-Limit Guard** | `AiRepository` (`lib/data/repositories/ai_repository.dart`) is purely local mock matching; when upgraded to an LLM Edge Function, it requires per-user rate limiting and strict tool-grounded data access. |

---

## 2. Performance Issues

| Impact | Area | Finding & Location |
| :--- | :--- | :--- |
| **High** | **`FutureBuilder` Inside `build()`** | `CustomerHomeScreen` (`customer_home_screen.dart:34`), `CustomerExploreScreen` (`customer_explore_screen.dart:38`), `CustomerBookingsScreen` (`customer_bookings_screen.dart:36`), `OwnerDashboardScreen` (`owner_dashboard_screen.dart:30`), `OwnerBookingRequestsScreen` (`owner_booking_requests_screen.dart:60`), and `OwnerGroundManagementScreen` (`owner_ground_management_screen.dart:110`) invoke repository futures directly inside `build()`, re-fetching on every `setState()`. |
| **High** | **No Pagination on Ground Lists** | `getAllGrounds()` and `searchGrounds()` (`supabase_ground_repository.dart`) fetch the entire `grounds` table without keyset pagination or limits. |
| **High** | **Missing Spatial & Full-Text Indexes** | `grounds` (`20261207000001_initial_schema.sql:25-44`) lacks a PostGIS `geography` column + GIST index for distance queries and a `tsvector` + GIN index for fast full-text search; `searchGrounds` uses unindexed `%ilike%`. |
| **Medium** | **Un-debounced Search Input** | `CustomerHomeScreen` (`customer_home_screen.dart:171`) and `CustomerExploreScreen` (`customer_explore_screen.dart:59`) call `setState()` on every keystroke without a 300 ms debounce. |
| **Medium** | **Uncached Network Images** | `GroundDetailScreen` (`ground_detail_screen.dart:60`) and `OwnerGroundManagementScreen` (`owner_ground_management_screen.dart:383`) use raw `Image.network` instead of `cached_network_image` with thumbnails. |
| **Medium** | **Coarse Riverpod Watching** | Screens watch entire `authProvider` instead of `.select(...)`, causing unnecessary widget rebuilds. |

---

## 3. HCI & Accessibility Violations (by Screen)

### Global (`lib/main.dart`, `lib/core/theme/`)
- **WCAG 1.4.4 (Text Scaling Blocked):** `lib/main.dart:50-53` clamps `textScaler` to `0.9–1.1`, preventing users with low vision from scaling text up to 200%.
- **Broken Dark Mode:** `app_theme.dart` defines `darkTheme`, but screens hardcode `Colors.white`, `Color(0xFFF8FAFC)`, and `AppColors.navy`, ignoring `Theme.of(context).colorScheme`.
- **Zero Semantic Labels:** `Semantics(` appears **0 times** across `lib/`. Screen readers lack meaningful labels on icon buttons, images, badges, and cards.
- **No Localization / RTL:** Only English strings exist; `flutter_localizations` and Urdu RTL are not configured.
- **No Reduce-Motion Support:** `AnimatedContainer` durations are hardcoded without checking `MediaQuery.disableAnimationsOf(context)`.

### Per-Screen Violations
- **`CustomerHomeScreen` (`lib/features/customer/screens/customer_home_screen.dart`)**:
  - **Fitts's Law:** Notification bell (`36x36`, line 66) and avatar are below `48x48dp`.
  - **Visibility of System Status:** No skeleton/shimmer loader while grounds load, no pull-to-refresh, no offline banner.
  - **Recognition over Recall:** No recent searches or saved filter chips.
- **`CustomerExploreScreen` (`lib/features/customer/screens/customer_explore_screen.dart`)**:
  - Missing empty-state recovery action ("Clear filters"), no sort/distance/price progressive disclosure (Hick's Law).
- **`GroundDetailScreen` (`lib/features/customer/screens/ground_detail_screen.dart`)**:
  - **Fitts's Law:** Circular nav/share/favorite buttons (`40x40`, line 497) are below `48x48dp`.
  - **User Control:** Toggling favorite has no Undo snackbar.
  - **Gestalt / Data Accuracy:** Hardcoded `_buildSpecTag` pills (`FIFA Synthetic 50mm`, `5-a-side / 7-a-side`) and `_buildAmenitiesGrid` ignore actual `ground.facilities` / `courts`.
- **`SlotBookingScreen` (`lib/features/booking/screens/slot_booking_screen.dart`)**:
  - **Color-Only State:** Booked vs available slots rely primarily on color + strikethrough without an explicit icon + semantic label (`Booked` / `Available` / `Selected`).
  - **Hardcoded Domain Data:** `Pitch A (5v5)` / `Pitch B (7v7)` and slot lists are hardcoded instead of driven by `courts`, `ground_operating_hours`, and `ground_slot_rules`.
  - **Fitts's Law / Error Prevention:** No hold countdown timer or explicit pay-at-venue vs online payment state flow.
- **`CustomerBookingsScreen` (`lib/features/customer/screens/customer_bookings_screen.dart`)**:
  - Missing booking status timeline, pull-to-refresh, and quick "Rebook" flexibility shortcut.
- **`CustomerProfileScreen` (`lib/features/customer/screens/customer_profile_screen.dart`)**:
  - **Fitts's Law:** Avatar camera button (`28x28`, line 72) is far below `48x48dp`.
  - **Dead Interactive Tiles:** Settings gear (`onTap: () {}`), My Bookings, Saved Pitches, Payment Methods, Notifications, and Help & Support tiles have empty handlers; stats (`16`, `4`, `4.9`) are hardcoded.
- **`LoginScreen` (`lib/features/auth/screens/login_screen.dart`) & `OtpVerificationScreen` (`lib/features/auth/screens/otp_verification_screen.dart`)**:
  - Password visibility icon button and `Wrap` links need explicit `Semantics` labels and `48x48dp` tap targets.
- **`OwnerDashboardScreen` (`lib/features/owner/screens/owner_dashboard_screen.dart`)**:
  - Hardcoded `'Apex Arena • Islamabad'` subtitle (line 141); notification bell (`36x36`) is non-interactive and below `48x48dp`.
- **`OwnerGroundManagementScreen` (`lib/features/owner/screens/owner_ground_management_screen.dart`)**:
  - Hardcoded timing strings (`04:00 PM - 02:00 AM`) and address (`Sector B, Bahria Town Phase 4`) not persisted to `ground_operating_hours` / `ground_slot_rules`; no court CRUD UI.

---

## 4. Dead Code

The following legacy files are **completely unreferenced** by `lib/main.dart`, `app_router.dart`, or any active feature screen:
- `lib/constants/app_colors.dart` (duplicate of `lib/core/constants/app_colors.dart`)
- `lib/screens/home_screen.dart`
- `lib/screens/login_screen.dart`
- `lib/screens/register_screen.dart`
- `lib/widgets/custom_button.dart`
- `lib/widgets/custom_text_field.dart`
- `lib/widgets/social_login_button.dart`

Unused constants/keys:
- `lib/core/constants/app_strings.dart` (defined but rarely used across screens, blocking localization).
- `lib/data/repositories/booking_repository.dart`: `MockBookingRepository.getOwnerRevenue` is bypassed by `OwnerDashboardScreen` inline fold.

---

## 5. Ranked Improvement List (Mapped to Phases 1–10)

1. **[P0 — Security & Integrity | Phase 1]** Add `courts`, `ground_operating_hours`, `ground_slot_rules`, `payments`, `notifications`, `device_tokens`, `reports`, `audit_logs`, `admin` role, `grounds.status`, GiST overlap exclusion (`EXCLUDE USING gist`), server-side `create_booking` with `hold_expires_at` + `pg_cron` expiry, PostGIS/tsvector indexes, review eligibility trigger/RLS, and pgTAP tests.
2. **[P0 — Security | Phase 2]** Migrate session storage to `flutter_secure_storage`, harden Storage MIME/size/folder policies + client EXIF strip/compress, add HMAC-SHA256 QR signing + Owner QR check-in scanner (`mobile_scanner`), remove owner mode bypass in `CustomerProfileScreen`, centralize error handling, and document `--obfuscate --split-debug-info` + Auth MFA/leaked-password settings.
3. **[P1 — Payments | Phase 3]** Implement `create-payment-session` and `payment-webhook` Edge Functions for JazzCash & EasyPaisa (sandbox), idempotent webhook verification, pay-at-venue option, and client payment/hold states.
4. **[P1 — Realtime & Push | Phase 4]** Add Supabase Realtime slot updates, FCM push notifications Edge Function + `notifications` table, unread badge, and in-app notification center.
5. **[P1 — GroundBot AI | Phase 5]** Implement `groundbot` Edge Function with tool-grounded live DB queries, per-user rate limiting, prompt-injection defense, and `MockAiRepository` fallback.
6. **[P1 — Admin | Phase 6]** Build role-gated Admin screens (approve/suspend grounds, resolve reports, audit logs, platform stats) backed by RLS.
7. **[P2 — HCI & Accessibility | Phase 7]** Build full Light/Dark `ThemeData` design tokens, fix 200% text scaling, add `Semantics` labels, `48x48dp` targets, non-color slot indicators, English + Urdu (RTL) localization, FAQ, skeleton loaders, undo/haptics, and offline banner.
8. **[P2 — Onboarding & Tour | Phase 8]** Add `showcaseview` role-specific app tours, contextual tips, `profiles.tour_version_seen` persistence, and Settings → Help replay.
9. **[P2 — Performance | Phase 9]** Replace `build()` `FutureBuilder`s with Riverpod `autoDispose`/`select()`, add keyset pagination, `cached_network_image`, 300 ms search debounce, and DevTools profiling.
10. **[P3 — Cleanup, Quality & Docs | Phase 10]** Remove dead legacy `lib/screens/`, `lib/widgets/`, `lib/constants/` files, run full `flutter analyze`, `flutter test`, `pgTAP`, and finalize `README.md`, Mermaid ER diagram, and `docs/SECURITY.md`.
