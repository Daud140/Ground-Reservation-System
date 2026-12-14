import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ground_zero/core/router/route_names.dart';
import 'package:ground_zero/data/repositories/auth_repository.dart';
import 'package:ground_zero/data/repositories/repository_providers.dart';
import 'package:ground_zero/features/auth/models/user_model.dart';
import 'package:ground_zero/features/auth/screens/login_screen.dart';
import 'package:ground_zero/features/auth/screens/otp_verification_screen.dart';

class _Signup extends MockAuthRepository {
  final requests = <(String, String, String, UserRole)>[];
  @override
  Future<UserModel?> getCurrentUser() async => null;
  @override
  Future<UserModel> signUp({
    required String name,
    required String email,
    required String phone,
    required String password,
    required UserRole role,
  }) async {
    requests.add((name, email, phone, role));
    throw OtpVerificationRequiredException(email);
  }
}

void main() {
  for (final role in UserRole.values) {
    testWidgets('390x844 ${role.name} signup keeps draft and opens OTP once', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.padding = const FakeViewPadding(top: 44);
      tester.view.viewInsets = const FakeViewPadding(bottom: 350);
      addTearDown(tester.view.reset);
      final repo = _Signup();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const LoginScreen(initialIsLogin: false),
          ),
          GoRoute(
            path: AppRoutes.verifyOtp,
            builder: (_, state) =>
                OtpVerificationScreen(email: state.extra! as String),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      void fits() {
        expect(
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .maxScrollExtent,
          0,
        );
        expect(find.text('Try the demo').hitTestable(), findsOneWidget);
        expect(find.text('Continue with Google').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      final fields = find.byType(TextField);
      await tester.tap(
        find.text(role == UserRole.owner ? 'Arena Owner' : 'Player'),
      );
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(fields.first).focusNode!.hasFocus,
        isTrue,
      );
      fits();
      await tester.enterText(fields.first, ' Test Player ');
      await tester.enterText(fields.at(1), 'test@example.invalid ');
      await tester.enterText(fields.at(2), '0092 300 1234567');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('2/2'), findsOneWidget);
      await tester.enterText(fields.first, 'Example!123');
      await tester.enterText(fields.last, 'Example!123');
      await tester.pumpAndSettle();
      fits();
      expect(find.text('All five requirements met'), findsOneWidget);
      await tester.tap(find.byTooltip('Show confirm password'));
      await tester.pump();
      expect(tester.widget<TextField>(fields.last).obscureText, isFalse);
      await tester.tap(find.text('Terms (draft)'));
      await tester.pumpAndSettle();
      expect(find.text('GroundZero terms (draft)'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('+923001234567'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(fields.last).obscureText, isTrue);
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
      await tester.tap(find.text('Create account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(repo.requests, [
        ('Test Player', 'test@example.invalid', '+923001234567', role),
      ]);
      expect(
        tester
            .widget<OtpVerificationScreen>(find.byType(OtpVerificationScreen))
            .email,
        'test@example.invalid',
      );
      await tester.ensureVisible(find.text('Wrong email? Change it'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wrong email? Change it'));
      await tester.pumpAndSettle();
      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('Test Player'), findsOneWidget);
      expect(find.text('test@example.invalid'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
