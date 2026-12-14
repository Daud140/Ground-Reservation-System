import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/validators.dart';

/// Enable only alongside the signed Send Email hook. A failed challenge must
/// never silently downgrade to the native verification endpoint.
abstract final class EmailCode {
  static const guarded = bool.fromEnvironment('GZ_GUARDED_OTP');

  static String _address(String input) {
    final value = input.trim().toLowerCase();
    if (Validators.validateEmail(value) != null) {
      throw const AuthException('Invalid email', code: 'email_address_invalid');
    }
    return value;
  }

  static Future<Map> _invoke(
    SupabaseClient client,
    String email,
    OtpType type, [
    String? code,
  ]) async {
    try {
      final result = await client.functions
          .invoke(
            'email-code',
            body: {
              'email': email,
              'purpose': type.name,
              'action': code == null ? 'prepare' : 'verify',
              'code': ?code,
            },
          )
          .timeout(const Duration(seconds: 15));
      return result.data as Map;
    } on FunctionException catch (e) {
      if (e.status == 429) {
        throw const AuthException('Too many requests', statusCode: '429');
      }
      if (e.status == 422) {
        throw const AuthException(
          'Invalid or expired code',
          code: 'otp_expired',
        );
      }
      throw const AuthException(
        'Email verification unavailable',
        statusCode: '503',
      );
    }
  }

  static Future<void> prepare(
    SupabaseClient client,
    String email,
    OtpType type,
  ) async {
    final address = _address(email);
    if (guarded) await _invoke(client, address, type);
  }

  static Future<AuthResponse> verify(
    SupabaseClient client,
    String email,
    String token,
    OtpType type,
  ) async {
    final address = _address(email);
    final code = token.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(code) ||
        (type != OtpType.signup && type != OtpType.recovery)) {
      throw const AuthException('Invalid OTP');
    }
    // Supabase uses "signup" for resend, but "email" for email verification.
    final verification = type == OtpType.signup ? OtpType.email : type;
    if (guarded) {
      final data = await _invoke(client, address, type, code);
      final hash = data['token_hash'];
      if (hash is! String || hash.isEmpty) {
        throw const AuthException(
          'Invalid or expired code',
          code: 'otp_expired',
        );
      }
      return client.auth.verifyOTP(type: verification, tokenHash: hash);
    }
    return client.auth.verifyOTP(
      email: address,
      token: code,
      type: verification,
    );
  }
}
