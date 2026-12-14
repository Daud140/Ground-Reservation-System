# GroundZero native Google sign-in

## Current Android test setup

The GroundZero project (groundzero-517512) has an external Google consent screen in Testing, a Web client for Supabase, and an Android client for the debug certificate below. The Supabase Google provider is enabled with nonce checks on. The initial role migration is deployed. The app includes the public Web client ID by default. No Google client secret is needed in the app.

For a normal build on this machine, run `flutter build apk --release`. The resulting APK is in `build/app/outputs/flutter-apk/app-release.apk`. Version 1.0.1 (build 2) can update version 1.0.0 (build 1) when the package and signing key match. Install the APK over the older app to preserve local data. For other signing keys, register a separate Android OAuth client before distributing the APK.

The following setup steps document how to reproduce the configuration in a new environment. Do not repeat them on the configured project.

## 1. Prepare the database

Apply only [the initial role migration](../supabase/migrations/20261212000001_google_initial_role.sql) once, before enabling Google. Check the migration history first. It expects the existing GroundZero profiles table, on_auth_user_created and trg_prevent_role_escalation triggers. Run [the rollback tests](../supabase/tests/google_initial_role.sql) separately on a disposable development project. They use synthetic Auth rows and finish with ROLLBACK. Never append the test body to a deployment.

Only a new Google profile starts with initial_role_pending. Its default customer value is provisional. Existing password accounts keep their original roles, including when Supabase links a verified Google identity. The RPC uses the signed-in ID and accepts customer or owner only. It sets the role and onboarding timestamp together. If interrupted, sign in again to resume.

## 2. Configure Google Auth Platform

1. In [Google Cloud](https://console.cloud.google.com/auth/clients), select or create the GroundZero project. Review any first-use terms before proceeding.
2. In Google Auth Platform select Get started. Set the app name to GroundZero, choose your support email, select External for personal Gmail accounts, and enter the developer contact email. Review the policies and save.
3. In Audience, add your own Google account under Test users while in testing. In Data Access use only openid, email and profile.
4. Under Clients select Create client → Web application. Name it GroundZero Supabase and register the authorized redirect URI `https://qkjmzxxgezhmvdmjgmae.supabase.co/auth/v1/callback`. Save the Web client ID and store the secret only in the Supabase provider settings. The native app uses the Web ID as serverClientId.
5. In the same project create an Android client with package `com.groundzero.ground_zero` and SHA-1 `B2:5E:8F:FF:B0:57:F8:BE:27:F5:4F:6F:A9:14:B8:A5:93:11:B3:BF`. This is the debug certificate from this Windows machine.

## 3. Check the signing keys

From the project root in Windows PowerShell run

```powershell
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
Set-Location android
.\gradlew.bat :app:signingReport
Set-Location ..
```

Read the SHA1 under each variant. The current release variant uses debug signing. Configure a proper release signing key before distribution, rerun the report and register another Android client for that distinct SHA-1. For Google Play installs register the Play app signing SHA-1 from Play Console → App integrity as well. See [Google's certificate guide](https://developers.google.com/android/guides/client-auth).

## 4. Connect Supabase and Flutter

1. In [Supabase Authentication → Sign In / Providers](https://supabase.com/dashboard/project/qkjmzxxgezhmvdmjgmae/auth/providers) open Google, enable it, put the Web client ID first in Client IDs, and add the Android client ID separated by a comma. Paste the Web secret in Client Secret. Leave nonce checking enabled. Save.
2. Connect a Google Play-enabled Android phone or emulator. For a different project, override the default Web ID with the new public ID ending in .apps.googleusercontent.com. From the project root run

```powershell
flutter run --dart-define=GOOGLE_WEB_CLIENT_ID=WEB_ID
```

For that other project, pass the same override when building the APK or app bundle. Never pass the client secret. For iOS also register an iOS client for the Runner bundle ID, include it in Supabase, add the reversed iOS client ID as a separate URL scheme under CFBundleURLTypes in ios/Runner/Info.plist, and supply --dart-define=GOOGLE_IOS_CLIENT_ID=IOS_ID. Keep the existing callback scheme.

## 5. Verify

- Tap Continue with Google and cancel. The form should remain usable. Repeat offline and check the retry message.
- Choose a new test account. The native chooser should lead to Final step without an email OTP. Close and reopen before selecting. The role screen should return.
- Pick Player or Owner. Confirm the correct home loads, then sign out and sign in again. The role screen should stay closed. Test the other role with another account.
- Test an existing verified password account with the same Google email. Confirm the linked account keeps its profile and role. If linking is rejected, use password login or Forgot password.

References include [Supabase Google setup](https://supabase.com/docs/guides/auth/social-sign-in/auth-google), [identity linking](https://supabase.com/docs/guides/auth/auth-identity-linking), [Android plugin](https://pub.dev/packages/google_sign_in_android) and [iOS plugin](https://pub.dev/packages/google_sign_in_ios).
