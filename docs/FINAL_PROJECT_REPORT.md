# GroundZero – Final Project Demo Report

**Project Title:** GroundZero (Sports Ground Reservation System)  
**Platform:** Flutter (Android / iOS / Web / Desktop)  
**Backend:** Supabase (PostgreSQL, Auth, Storage, Edge Functions) + Resend SMTP  
**State Management & Routing:** `flutter_riverpod` + `go_router`  

---

## 1. Executive Summary

**GroundZero** is a full-stack mobile sports arena reservation system connecting **Players (Customers)** and **Ground Owners** across Islamabad and Rawalpindi. Players can discover grounds by sport, location, price, and rating, inspect live slot availability, reserve courts without double-booking, pay via JazzCash / EasyPaisa (sandbox) or Pay at Venue, and receive an HMAC-SHA256-signed QR match pass. Ground Owners can manage venue pricing, photos, and facilities, approve/reject booking requests, track confirmed revenue, and scan player QR passes at check-in.

---

## 2. System Architecture Diagram

```mermaid
flowchart TB
    subgraph Client["Flutter Mobile App (Dart)"]
        UI["Screens & Widgets (Customer, Owner, Auth, OTP, QR Scanner)"]
        Router["go_router (Role & Auth Guards)"]
        State["flutter_riverpod Providers"]
        Repos["Repository Layer (Auth, Ground, Booking, Review, Payment, CheckIn, AI)"]
        Local["Offline Fallback (Hive + FakeDatabase) & flutter_secure_storage"]
    end

    subgraph Supabase["Supabase Cloud (Hosted Backend)"]
        Auth["Supabase Auth (Email/Password + 6-Digit OTP)"]
        DB["PostgreSQL + PostGIS + GiST Exclusion + RLS + Triggers + RPCs"]
        Storage["Supabase Storage (avatars & ground-images buckets)"]
        Edge["Supabase Edge Functions (Deno/TypeScript)"]
    end

    subgraph External["External Services"]
        Resend["Resend SMTP (smtp.resend.com:465)"]
        Gateways["JazzCash / EasyPaisa Sandbox Checkout & Webhooks"]
    end

    UI --> Router
    UI --> State
    State --> Repos
    Repos --> Local
    Repos --> Auth
    Repos --> DB
    Repos --> Storage
    Repos --> Edge
    Auth --> Resend
    Edge --> DB
    Edge --> Gateways
    Gateways --> Edge
```

---

## 3. Entity-Relationship Diagram (ERD)

```mermaid
erDiagram
    AUTH_USERS ||--|| PROFILES : "1:1 via id"
    PROFILES ||--o{ GROUNDS : "owns (owner_id)"
    PROFILES ||--o{ BOOKINGS : "books (customer_id)"
    PROFILES ||--o{ BOOKINGS : "manages (owner_id)"
    PROFILES ||--o{ REVIEWS : "writes"
    PROFILES ||--o{ FAVORITES : "saves"
    PROFILES ||--o{ NOTIFICATIONS : "receives"
    PROFILES ||--o{ DEVICE_TOKENS : "registers"
    PROFILES ||--o{ REPORTS : "submits"
    PROFILES ||--o{ AUDIT_LOGS : "acts"

    GROUNDS ||--o{ COURTS : "contains"
    GROUNDS ||--o{ GROUND_IMAGES : "has"
    GROUNDS ||--o{ GROUND_OPERATING_HOURS : "defines"
    GROUNDS ||--|| GROUND_SLOT_RULES : "enforces"
    GROUNDS ||--o{ BOOKINGS : "reserved in"
    GROUNDS ||--o{ REVIEWS : "receives"
    GROUNDS ||--o{ FAVORITES : "saved by"

    COURTS ||--o{ BOOKINGS : "scheduled on"
    BOOKINGS ||--o{ PAYMENTS : "paid via"
    BOOKINGS ||--o| REVIEWS : "verified by"
```

---

## 4. Database Schema & Security Architecture

### 4.1 Database Tables Summary
| Table | Purpose | Key Constraints & Indexes |
| :--- | :--- | :--- |
| `profiles` | User profile linked 1:1 to `auth.users` | PK `id`, UNIQUE `email`, `role IN ('customer','owner','admin')`, role-escalation trigger |
| `grounds` | Sports venues, pricing, moderation status | PK `id`, FK `owner_id`, `status IN ('pending_review','approved','suspended')`, PostGIS GIST & `tsvector` GIN indexes |
| `courts` | Individual pitches/courts per ground | PK `id`, FK `ground_id`, UNIQUE `(ground_id, name)` |
| `ground_operating_hours` | Daily open/close hours (weekday `0..6`) | PK `id`, FK `ground_id`, UNIQUE `(ground_id, weekday)` |
| `ground_slot_rules` | Allowed durations, buffer, peak pricing | PK `id`, UNIQUE FK `ground_id` |
| `ground_images` | Multiple venue photo URLs | PK `id`, FK `ground_id`, ordered by `display_order` |
| `bookings` | Reservations with interval & hold expiry | PK `id`, `period tstzrange`, `EXCLUDE USING gist (court_id WITH =, period WITH &&)` |
| `payments` | Idempotent payment records (`PKR`) | PK `id`, FK `booking_id`, UNIQUE `idempotency_key`, UNIQUE `provider_ref`, `service_role` writes only |
| `reviews` | Verified customer ratings & comments | PK `id`, FK `ground_id`, UNIQUE FK `booking_id` (`completed` booking required) |
| `favorites` | Saved grounds per user | Composite PK `(user_id, ground_id)` |
| `notifications` | In-app notification records | PK `id`, FK `user_id`, partial index on unread (`read_at IS NULL`) |
| `device_tokens` | Push tokens per user/platform | PK `id`, FK `user_id`, UNIQUE `(user_id, token)` |
| `reports` | User-submitted moderation reports | PK `id`, FK `reporter_id`, `target_type IN ('ground','review','user')` |
| `audit_logs` | Immutable trail of sensitive changes | PK `id`, populated by triggers on `bookings`, `grounds`, `profiles`; admin read-only |

### 4.2 Database Functions, Triggers & Cron
- **Triggers:** `handle_new_user` (auto-creates `profiles`), `prevent_role_escalation`, `recalculate_ground_rating`, `log_audit_event` (bookings/grounds/profiles), `set_updated_at`.
- **RPC Functions:**
  - `create_booking`: Validates operating hours, slot duration rules, lead/advance limits, peak pricing, sets 10-minute `hold_expires_at` for online payments, and generates an unguessable `booking_code` via `gen_random_bytes`.
  - `process_payment_webhook`: Atomically verifies exact `amount`/`currency`, confirms bookings, or marks late/conflicting payments as `refund_required` with an `audit_logs` record.
  - `update_booking_status`, `get_booked_slots` (no PII), `get_owner_revenue`, `expire_stale_booking_holds` (scheduled via `pg_cron`).

---

## 5. Evaluation Criteria Mapping

### 5.1 Project Completeness
- **Authentication & Verification:** Onboarding, Role Selection, Login, Registration with strong password validation, 6-digit Email OTP verification (`OtpVerificationScreen`) via Resend SMTP, Password Reset, and encrypted session persistence (`flutter_secure_storage`).
- **Customer Workflow:** Home discovery, Search & Sport/Price/Rating filters, Ground Details, Favorites, Dynamic Slot Booking with JazzCash/EasyPaisa/Pay at Venue, Digital QR Match Pass, Booking History & Cancellation, Profile & Avatar Upload, GroundBot AI Assistant.
- **Owner Workflow:** Revenue Dashboard, Booking Requests (Accept/Reject/Cancel), Ground Management (Pricing, Surface, Facilities, Operating Switches, Photo Upload), and HMAC-SHA256 QR Check-In Scanner (`OwnerCheckInScannerScreen`).
- **Automated Verification:** `flutter analyze` passes with **0 issues**; `flutter test` passes **49/49 tests** (unit, auth/OTP, payment, security, and multi-viewport responsive overflow tests).

### 5.2 Data Source
- **Live Cloud Data Source:** Hosted **Supabase PostgreSQL** database (`supabase/migrations/20261207000001` through `20261211000001`), **Supabase Storage** (`avatars`, `ground-images`), and **4 Supabase Edge Functions** (`sign-qr-pass`, `verify-checkin`, `create-payment-session`, `payment-webhook`).
- **Offline / Demo Fallback:** Local **Hive** persistence + `FakeDatabase` seed data automatically work when `SUPABASE_URL` / `SUPABASE_ANON_KEY` are omitted.

### 5.3 GitHub Repository
- Hosted at `https://github.com/Daud140/Ground-Reservation-System.git` with structured commits across `main` and `supabase-backend`.
- *(Action item: commit & push your latest local Phase 1–3 upgrades before your final demo.)*

### 5.4 Project Documentation
- [README.md](file:///c:/Users/User/.gemini/antigravity-ide/scratch/Ground-Reservation-System/README.md): Build, obfuscation, Edge Function deployment, and Auth dashboard settings.
- [docs/AUDIT.md](file:///c:/Users/User/.gemini/antigravity-ide/scratch/Ground-Reservation-System/docs/AUDIT.md): Security, performance, HCI/accessibility, and dead-code audit.
- [docs/PLAN.md](file:///c:/Users/User/.gemini/antigravity-ide/scratch/Ground-Reservation-System/docs/PLAN.md) & [docs/DEPENDENCIES.md](file:///c:/Users/User/.gemini/antigravity-ide/scratch/Ground-Reservation-System/docs/DEPENDENCIES.md): Phase plans and pinned dependency justifications.
- [supabase/tests/database_v2_test.sql](file:///c:/Users/User/.gemini/antigravity-ide/scratch/Ground-Reservation-System/supabase/tests/database_v2_test.sql) & [supabase/functions/tests/payment_functions_test.ts](file:///c:/Users/User/.gemini/antigravity-ide/scratch/Ground-Reservation-System/supabase/functions/tests/payment_functions_test.ts): Database RLS/GiST and Edge Function test suites.

### 5.5 Google Play Store Deployment Checklist
To upload the app to Google Play Store:
1. **Create an Upload Keystore** (`keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`) and configure `android/key.properties` (keep keystore private).
2. **Verify `android/app/build.gradle.kts`:** Unique `applicationId`, release `signingConfig`, and incremented `versionCode`/`versionName`.
3. **Build Obfuscated App Bundle (`.aab`):**
   ```powershell
   flutter build appbundle --release --obfuscate --split-debug-info=build/debug-info --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLISHABLE_OR_ANON_KEY
   ```
4. **Google Play Console:** Create the app, upload `build/app/outputs/bundle/release/app-release.aab` to Internal/Closed Testing or Production, complete Store Listing (screenshots, icon, privacy policy URL, Data Safety form), and submit for review.
