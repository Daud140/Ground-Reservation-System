import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Maps internal exceptions to plain-language user messages.
/// Never exposes raw stack traces, SQL errors, or internal keys to the UI.
class AppErrorHandler {
  AppErrorHandler._();

  static void logDatabaseError(PostgrestException error) {
    if (kDebugMode) debugPrint('Database ${error.code}: ${error.message}; details: ${error.details}');
  }

  static void logAuthError(AuthException error) {
    if (!kDebugMode) return;
    final message = error.message
        .replaceAll(RegExp(r'\S+@\S+'), '[email]')
        .replaceAll(RegExp(r'\b\d{6,}\b'), '[code]');
    debugPrint('Auth ${error.statusCode} ${error.code}: $message');
  }

  static String friendlyMessage(Object error, [StackTrace? stackTrace]) {
    if (error is AuthException) {
      logAuthError(error);
    } else if (kDebugMode) {
      debugPrint('GROUNDZERO_ERROR: $error');
      if (stackTrace != null) {
        debugPrint('$stackTrace');
      }
    }

    final errStr = error.toString();
    if (error.runtimeType.toString() == 'SocketException' ||
        error.runtimeType.toString() == 'ClientException' ||
        errStr.contains('SocketException') ||
        errStr.contains('Failed host lookup')) {
      return 'No internet connection. Please check your network and try again.';
    }
    if (error is AuthException) {
      final msg = error.message.toLowerCase();
      if (const {'email_exists','identity_already_exists','user_already_exists'}.contains(error.code) || msg.contains('already registered')) {
        return 'This email already has an account. Log in with your password or use Forgot password.';
      }
      if (error.code == 'same_password') {
        return 'Choose a different password from your current one.';
      }
      if (error.code == 'weak_password') {
        return 'Choose a stronger password that meets all five requirements.';
      }
      if (msg.contains('invalid login credentials')) {
        return 'Invalid email or password. Please check your credentials.';
      }
      if (msg.contains('email not confirmed')) {
        return 'Please verify your email address before signing in.';
      }
      if (error.statusCode == '429' || error.code == 'over_email_send_rate_limit') {
        return 'Too many attempts. Wait a minute before requesting another code.';
      }
      // Supabase also wraps HTTP 5xx responses in AuthRetryableFetchException.
      if (msg.contains('only send testing emails')) {
        return 'Email delivery is in test mode. Use the registered test inbox.';
      }
      if (msg.contains('error sending') && msg.contains('email')) {
        return 'We couldn’t send the code by email. Contact support if this continues.';
      }
      if (error.statusCode?.startsWith('5') == true) {
        return 'The sign-in service is unavailable. Please try again later.';
      }
      if (error is AuthRetryableFetchException) {
        return 'Could not reach the sign-in service. Check your connection and try again.';
      }
      if (error.code == 'otp_expired' || msg.contains('invalid or expired')) {
        return 'This code is incorrect or expired. Check your latest email or request a new code.';
      }
      if (msg.contains('invalid token') || msg.contains('invalid otp')) {
        return 'Incorrect code. Enter the six digits in your latest email.';
      }
      if (msg.contains('expired')) {
        return 'Your verification code has expired. Please request a new one.';
      }
      if (msg.contains('rate limit') || msg.contains('too many')) {
        return 'Too many attempts. Please wait a moment and try again.';
      }
      return 'Authentication failed. Please check your details and try again.';
    }
    if (error is PostgrestException) {
      final msg = error.message.toLowerCase();
      if (msg.contains('double-booking') || error.code == '23P01' || error.code == '23505') {
        return 'This time slot is already reserved. Please choose another slot.';
      }
      if (msg.contains('permission denied') || error.code == '42501') {
        return 'You do not have permission to perform this action.';
      }
      return 'Could not complete the request right now. Please try again.';
    }
    if (error is StorageException) {
      return 'Image upload failed. Ensure the file is a JPEG, PNG, or WebP under 5 MB.';
    }
    if (error is FunctionException) {
      return 'Service temporarily unavailable. Please try again in a moment.';
    }

    final raw = error.toString().replaceFirst('Exception: ', '').trim();
    if (raw.isEmpty ||
        raw.contains('StackTrace') ||
        raw.contains('Postgres') ||
        raw.contains('Exception:')) {
      return 'Something went wrong. Please try again.';
    }
    return raw;
  }
}
