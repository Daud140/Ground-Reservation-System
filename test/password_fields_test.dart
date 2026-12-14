import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ground_zero/core/theme/app_theme.dart';
import 'package:ground_zero/core/utils/validators.dart';
import 'package:ground_zero/features/auth/screens/login_screen.dart';
import 'package:ground_zero/features/auth/screens/password_screen.dart';
import 'package:ground_zero/features/auth/widgets/new_password_fields.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// The form must validate locally without contacting Auth.
class _UnusedClient extends Fake implements SupabaseClient {}

void main() {
  for (final flow in ['Sign up', 'Change password', 'Reset password']) {
    testWidgets('$flow requires a matching strong password', (tester) async {
      final signup = flow == 'Sign up';
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: signup
                ? const LoginScreen(initialIsLogin: false)
                : PasswordScreen(
                    client: _UnusedClient(),
                    recovery: flow == 'Reset password',
                  ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (signup) {
        await tester.enterText(find.byType(TextField).at(0), 'Ali Raza');
        await tester.enterText(find.byType(TextField).at(1), 'ali@example.org');
        await tester.enterText(find.byType(TextField).at(2), '03001234567');
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
      }
      final fields = find.descendant(
        of: find.byType(NewPasswordFields),
        matching: find.byType(TextField),
      );
      bool enabled() =>
          tester
              .widget<GradientButton>(find.byType(GradientButton))
              .onPressed !=
          null;
      expect(enabled(), isFalse);
      for (final label in Validators.passwordRules.keys) {
        expect(find.text(label), findsOneWidget);
      }
      for (final field in tester.widgetList<TextField>(fields)) {
        expect(field.autofillHints, contains(AutofillHints.newPassword));
        expect(field.obscureText, isTrue);
      }
      expect(find.text('Password strength: Weak'), findsOneWidget);
      await tester.ensureVisible(fields.first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show new password'));
      await tester.pump();
      expect(tester.widget<TextField>(fields.first).obscureText, isFalse);
      await tester.enterText(fields.first, 'Abcdefg1');
      await tester.enterText(fields.last, 'Abcdefg1');
      await tester.pump();
      expect(find.text('Password strength: Medium'), findsOneWidget);
      expect(enabled(), isFalse);
      await tester.enterText(fields.first, 'Abcdefg1!');
      await tester.pump();
      expect(find.text('Password strength: Strong'), findsOneWidget);
      expect(find.text('Passwords do not match'), findsOneWidget);
      expect(enabled(), isFalse);
      await tester.enterText(fields.last, 'Abcdefg1!');
      await tester.pump();
      expect(find.text('Passwords match'), findsOneWidget);
      if (signup) {
        expect(enabled(), isFalse);
        await tester.tap(find.byType(Checkbox));
        await tester.pump();
      }
      expect(enabled(), isTrue);
      await tester.enterText(fields.first, '');
      await tester.pump();
      expect(enabled(), isFalse);
    });
  }
}
