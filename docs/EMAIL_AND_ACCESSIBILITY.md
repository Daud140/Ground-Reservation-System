# GroundZero email setup and acceptance checks

## Hosted email configuration

The repository configures the local Supabase stack. The hosted project has its own settings.

1. In Resend, open **Domains** and select **Add domain**. Enter a sending domain you control. Copy the DNS records shown into your domain provider and verify them in Resend. With the Resend test sender, delivery is limited to your own Resend account email. [Resend domains](https://resend.com/docs/dashboard/domains/introduction)
2. In **API Keys**, create a sending key restricted to the verified domain. In the Supabase project's **Authentication → Emails → SMTP Settings**, enable custom SMTP. Use host `smtp.resend.com`, port `465`, username `resend`, and the sending key as the SMTP password. Set the sender address on that domain and the sender name to GroundZero. [Resend integration](https://resend.com/docs/send-with-supabase-smtp)
3. In **Authentication → Sign In / Providers**, enable email sign-ups and **Confirm email**. In the Email provider settings, set the email OTP length to 6 and expiration to 600 seconds. In **Authentication → Emails → Templates**, use the repository files `supabase/templates/confirmation.html` for **Confirm signup** and `supabase/templates/recovery.html` for **Reset password**. Both display `{{ .Token }}`. [Supabase templates](https://supabase.com/docs/guides/auth/auth-email-templates)
4. Check **Authentication → Rate Limits** for the hosted project's effective limits. The app waits 60 seconds before allowing another code request. Server-wide sending limits also apply. HTTP 429 means the server has throttled the request. [Supabase rate limits](https://supabase.com/docs/guides/auth/rate-limits)

5. Open **Authentication → URL Configuration**. For this mobile-only app set **Site URL** to `com.groundzero.ground-zero://auth-callback/` and save. Under **Redirect URLs** choose **Add URL** and allow that same address. Rebuild the mobile app to register the scheme. A confirmation link without an explicit redirect falls back to Site URL, which explains a localhost destination when the default is still set. The code templates avoid opening a link. [Redirect URLs](https://supabase.com/docs/guides/auth/redirect-urls)
6. Save both template bodies and inspect a new email for the GroundZero sender address, six digits and ten-minute expiry. Match the delivery in Resend's email logs. A successful resend request alone does not establish delivery.

| Flutter action | Supabase template |
| --- | --- |
| `signUp` or signup `resend` | Confirm signup |
| `resetPasswordForEmail` including recovery resends | Reset password |
| `signInWithOtp` for an existing user | Magic Link |

## Functional checks

- **Connection.** Fetch active grounds with the project's publishable key. A list confirms that the project, key, API permissions and current network work for this operation. An HTTP response at the project URL shows DNS and network reachability. In a debug build the database log includes the code, message and details. Code 42501 indicates a permission failure. Check both table privileges and the row policies for that operation.
- **Sign-up.** Create one account per role using test inboxes. Verify the six digits, check the assigned home and relaunch to check session restoration. Attempt the opposite role's route. The expected destination is the current account's own home.
- **Recovery.** Request a code for a test account. Compare the prompt with an unused email. Check incorrect and expired codes, paste a valid code, choose a new password and sign in again. A recovery session is isolated from the normal application session.
- **Network loss.** Disconnect during verification and retry after reconnecting. An incorrect or expired code requires re-entry or a fresh code. A network failure should allow retry.

## Implemented interaction changes

| Change | Nielsen heuristic | Shneiderman rule |
| --- | --- | --- |
| Startup status and retry, OTP countdown and disabled busy actions | Visibility of system status | Offer informative feedback |
| Password guidance and inline field errors | Help users recognize, diagnose and recover from errors | Prevent errors |
| Six code boxes with one pasteable, autofill-enabled input | Flexibility and efficiency of use | Seek universal usability |
| Labeled password visibility controls and semantic code field | Recognition rather than recall | Reduce short-term memory load |
| Role-aware home after verification and success feedback after recovery | Match between system and the real world | Design dialogs to yield closure |
| Confirmation before logout with an option to stay signed in | User control and freedom | Keep users in control |
| Shared navigation labels, selected-tab semantics and minimum-height tabs | Consistency and standards | Strive for consistency |
| System text scaling and wrapping on narrow login screens | Aesthetic and minimalist design | Seek universal usability |

The automated layout suite exercises three phone sizes and the login screen at 200% text. It does not certify contrast or screen-reader behavior across every screen.
