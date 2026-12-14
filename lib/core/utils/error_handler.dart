import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Maps internal exceptions to plain-language user messages.
/// Never exposes raw stack traces, SQL errors, or internal keys to the UI.
enum AuthField { email, phone, password }

class AppErrorHandler {
  static AuthField? fieldFor(Object error) {
    if (error is! AuthException) return null;
    if (error.statusCode?.startsWith('5') == true ||
        const {'408', '429'}.contains(error.statusCode)) {
      return null;
    }
    final message = error.message.toLowerCase();
    if (const {
          'email_address_invalid',
          'email_exists',
          'identity_already_exists',
          'user_already_exists',
        }.contains(error.code) ||
        message.contains('already registered')) {
      return AuthField.email;
    }
    if (error is AuthWeakPasswordException ||
        const {'weak_password', 'same_password'}.contains(error.code)) {
      return AuthField.password;
    }
    if (error.code == 'phone_exists') return AuthField.phone;
    if (error.code == 'validation_failed' ||
        error.statusCode == '422' ||
        (error.statusCode == '400' &&
            error.code == null &&
            !message.contains('credentials') &&
            !message.contains('not confirmed') &&
            !message.contains('invalid email or password'))) {
      if (message.contains('phone')) return AuthField.phone;
      if (message.contains('email')) return AuthField.email;
      if (message.contains('password')) return AuthField.password;
    }
    return null;
  }

  AppErrorHandler._();

  static void logDatabaseError(PostgrestException error) {
    if (kDebugMode) {
      debugPrint('Database ');
    }
  }

  static void logAuthError(AuthException error) {
    if (!kDebugMode) return;
    debugPrint('Auth ${error.statusCode} ${error.code}');
  }

  static String friendlyMessage(Object error, [StackTrace? stackTrace]) {
    if (error is AuthException) {
      logAuthError(error);
    } else if (kDebugMode) {
      debugPrint('GROUNDZERO_ERROR: ${error.runtimeType}');
      if (stackTrace != null) {
        debugPrint('$stackTrace');
      }
    }

    // A response from the server takes priority over transport words in its body.
    if (error is AuthException) {
      final msg = error.message.toLowerCase();
      if (error.code == 'too_many_attempts') {
        return 'Too many incorrect attempts. Request a new code.';
      }
      if (error.statusCode == '429') {
        return 'Too many requests. Wait before trying again.';
      }
      if (msg.contains('only send testing emails')) {
        return 'Email delivery is in test mode. Use the registered test inbox.';
      }
      if (msg.contains('error sending') && msg.contains('email')) {
        return 'We couldn’t send the code by email. Contact support if this continues.';
      }
      if (error.statusCode?.startsWith('5') == true) {
        return 'The sign-in service is unavailable. Please try again later.';
      }
      if (msg.contains('invalid api key') ||
          msg.contains('no api key found') ||
          error.code == 'invalid_api_key') {
        return 'GroundZero’s sign-in configuration needs attention. Please contact support.';
      }
    }
    final errStr = error.toString();
    final transport = errStr.toLowerCase();
    if (transport.contains('gz_device_offline')) {
      return 'You’re offline. Reconnect and try again.';
    }
    if (transport.contains('timeoutexception') ||
        transport.contains('timed out') ||
        error is AuthException && error.statusCode == '408') {
      return 'The request timed out. Check for a response before trying again.';
    }
    if (transport.contains('handshakeexception') ||
        transport.contains('certificate_verify_failed')) {
      return 'A secure connection could not be established. Check your device clock and try again.';
    }
    if (error is FormatException ||
        error is AuthUnknownException ||
        transport.contains('formatexception')) {
      return 'The service returned an unexpected response. Please try again later.';
    }
    if (error.runtimeType.toString() == 'SocketException' ||
        error.runtimeType.toString() == 'ClientException' ||
        errStr.contains('ClientException') ||
        errStr.contains('SocketException') ||
        errStr.contains('Failed host lookup')) {
      return 'Could not reach GroundZero. Check your internet connection or try again later.';
    }
    if (error is AuthException) {
      final msg = error.message.toLowerCase();
      if (error.code == 'email_address_invalid') {
        return 'Enter a valid email address.';
      }
      if (const {
            'email_exists',
            'identity_already_exists',
            'user_already_exists',
          }.contains(error.code) ||
          msg.contains('already registered')) {
        return 'This email already has an account. Log in with your password or use Forgot password.';
      }
      if (error.code == 'same_password') {
        return 'Choose a different password from your current one.';
      }
      if (error is AuthWeakPasswordException || error.code == 'weak_password') {
        return 'Choose a stronger password that meets all five requirements.';
      }
      if (error.code == 'invalid_credentials' ||
          msg.contains('invalid login credentials') ||
          msg.contains('invalid email or password')) {
        return 'Invalid email or password. Please check your credentials.';
      }
      if (error.code == 'email_not_confirmed' ||
          msg.contains('email not confirmed')) {
        return 'Please verify your email address before signing in.';
      }
      if (msg.contains('too many failed') ||
          msg.contains('maximum number of attempts')) {
        return 'Too many incorrect attempts. Request a new code.';
      }
      if (error.code == 'over_email_send_rate_limit' ||
          error.code == 'over_request_rate_limit') {
        return 'Too many requests. Wait before trying again.';
      }
      if (error is AuthRetryableFetchException) {
        return 'Could not reach the sign-in service. Check your connection and try again.';
      }
      if (msg.contains('invalid or expired') ||
          msg.contains('invalid or has expired') ||
          msg.contains('expired or invalid')) {
        return 'This code is incorrect or expired. Check your latest email or request a new code.';
      }
      if (error.code == 'otp_invalid' ||
          msg.contains('invalid token') ||
          msg.contains('invalid otp')) {
        return 'Incorrect code. Enter the six digits in your latest email.';
      }
      if (error.code == 'otp_expired' || msg.contains('expired')) {
        return 'Your verification code has expired. Please request a new one.';
      }
      if (msg.contains('rate limit') || msg.contains('too many')) {
        return 'Too many attempts. Please wait a moment and try again.';
      }
      return switch (fieldFor(error)) {
        AuthField.email => 'Check your email address.',
        AuthField.phone =>
          error.code == 'phone_exists'
              ? 'This phone number is already in use.'
              : 'Check your phone number.',
        AuthField.password => 'Check the password requirements and try again.',
        null =>
          error.code == 'validation_failed' || error.statusCode == '422'
              ? 'Check your details and correct any invalid fields before trying again.'
              : 'Authentication failed. Please check your details and try again.',
      };
    }
    if (error is PostgrestException) {
      final msg = error.message.toLowerCase();
      if (msg.contains('double-booking') ||
          error.code == '23P01' ||
          error.code == '23505') {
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
