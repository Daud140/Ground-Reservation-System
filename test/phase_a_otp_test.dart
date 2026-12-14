import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ground_zero/core/utils/error_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'OTP failures have actionable messages without guessing ambiguous errors',
    () {
      String message(String code, [String text = '']) =>
          AppErrorHandler.friendlyMessage(AuthException(text, code: code));
      expect(message('otp_expired'), contains('expired'));
      expect(message('otp_invalid'), contains('Incorrect code'));
      expect(message('too_many_attempts'), contains('incorrect attempts'));
      expect(
        message('over_email_send_rate_limit'),
        contains('Too many requests'),
      );
      expect(
        message('otp_expired', 'Token has expired or is invalid'),
        contains('expired'),
      );
      expect(
        message('otp_expired', 'Token is invalid or has expired'),
        contains('incorrect or expired'),
      );
      expect(
        message('unexpected_failure', 'Error sending recovery email'),
        contains('send the code'),
      );
    },
  );

  test('both email formats use one code, no confirmation link', () {
    for (final purpose in ['confirmation', 'recovery']) {
      for (final ext in ['txt', 'html']) {
        final body = File('supabase/templates/$purpose.$ext')
            .readAsStringSync();
        expect('{{ .Token }}'.allMatches(body), hasLength(1));
        expect(body, isNot(contains('ConfirmationURL')));
        if (ext == 'html') {
          expect(body, contains('#0B1220'));
          expect(body, contains('#C6F432'));
        }
      }
    }
  });
}
