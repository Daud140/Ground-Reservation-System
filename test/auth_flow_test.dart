import 'dart:typed_data';

import 'package:hive/hive.dart';
import 'package:ground_zero/core/storage/hive_boxes.dart';
import 'package:ground_zero/core/storage/local_storage_service.dart';
import 'package:flutter/material.dart';
import 'package:ground_zero/core/router/app_router.dart';
import 'package:ground_zero/core/router/route_names.dart';
import 'package:ground_zero/features/auth/providers/auth_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ground_zero/core/theme/app_theme.dart';
import 'package:ground_zero/data/demo/fake_database.dart';
import 'package:ground_zero/features/auth/models/user_model.dart';
import 'package:ground_zero/features/auth/screens/onboarding_screen.dart';
import 'package:ground_zero/features/auth/screens/role_selection_screen.dart';
import 'package:ground_zero/features/auth/screens/login_screen.dart';
import 'package:ground_zero/features/auth/screens/otp_verification_screen.dart';

class _RestoredAuth extends AuthNotifier {
  _RestoredAuth(this.role);
  final UserRole role;

  @override
  AuthState build() => AuthState(
    user: UserModel(
      id: 'test',
      email: 'test@example.invalid',
      name: 'Player',
      phone: '',
      role: role,
    ),
  );
}

void main() {
  for (final role in UserRole.values) {
    testWidgets(
      'A restored ${role.name} session cannot enter the other role’s home',
      (tester) async {
        final container = ProviderContainer(
          overrides: [authProvider.overrideWith(() => _RestoredAuth(role))],
        );
        addTearDown(container.dispose);
        final router = container.read(appRouterProvider);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pump();
        final own = role == UserRole.owner
            ? AppRoutes.ownerRoot
            : AppRoutes.customerRoot;
        final other = role == UserRole.owner
            ? AppRoutes.customerRoot
            : AppRoutes.ownerRoot;
        expect(router.routerDelegate.currentConfiguration.uri.path, own);
        router.go(other);
        await tester.pump();
        expect(router.routerDelegate.currentConfiguration.uri.path, own);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 2));
      },
    );
  }
  setUp(() {
    FakeDatabase.instance.init();
  });

  group('FakeDatabase & Authentication Unit Tests', () {
    test('Pre-loads customer@groundzero.sport and owner@groundzero.sport with 123456', () {
      final customer = FakeDatabase.instance.authenticate(
        'customer@groundzero.sport',
        '123456',
      );
      expect(customer, isNotNull);
      expect(customer!.role, equals(UserRole.customer));
      expect(customer.email, equals('customer@groundzero.sport'));

      final owner = FakeDatabase.instance.authenticate(
        'owner@groundzero.sport',
        '123456',
      );
      expect(owner, isNotNull);
      expect(owner!.role, equals(UserRole.owner));
      expect(owner.email, equals('owner@groundzero.sport'));
    });

    test('Throws exception on incorrect password', () {
      expect(
        () => FakeDatabase.instance.authenticate(
          'customer@groundzero.sport',
          'wrong_pass',
        ),
        throwsException,
      );
    });
  });

  group('Onboarding Screen Widget Tests', () {
    testWidgets(
      'Renders Skip button, 01/03 page indicator, and Continue GradientButton',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const MaterialApp(home: OnboardingScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Skip'), findsOneWidget);
        expect(find.text('01/03'), findsOneWidget);
        expect(find.text('Continue'), findsOneWidget);
        expect(find.textContaining('Find nearby turf'), findsOneWidget);
        expect(find.byType(GradientButton), findsOneWidget);
      },
    );
  });

  group('Role Selection Screen Widget Tests', () {
    testWidgets(
      'Renders Step 1 of 3, selectable cards, and updates Continue button text',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(400, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(const MaterialApp(home: RoleSelectionScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Step 1 of 3'), findsOneWidget);
        expect(find.text('How will you use GroundZero?'), findsOneWidget);
        expect(find.text('I want to play'), findsOneWidget);
        expect(find.text('I own a ground'), findsOneWidget);

        // Initially customer is selected
        expect(find.text('Continue as Player'), findsOneWidget);

        // Scroll and tap owner card
        final ownerCard = find.text('I own a ground');
        await tester.ensureVisible(ownerCard);
        await tester.tap(ownerCard);
        await tester.pumpAndSettle();

        expect(find.text('Continue as Owner'), findsOneWidget);

        // Tap customer card back
        final customerCard = find.text('I want to play');
        await tester.ensureVisible(customerCard);
        await tester.tap(customerCard);
        await tester.pumpAndSettle();

        expect(find.text('Continue as Player'), findsOneWidget);
      },
    );
  });

  group('Login & Sign Up Screen Widget Tests', () {
    testWidgets(
      'Renders toggle, remember me, forgot password, Google button, and one-tap demo buttons',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(400, 1100);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const ProviderScope(child: MaterialApp(home: LoginScreen())),
        );
        await tester.pumpAndSettle();

        // Top header toggle
        expect(find.text('Log In'), findsWidgets);
        expect(find.text('Sign Up'), findsOneWidget);

        // Inputs & options
        expect(find.text('Remember me'), findsOneWidget);
        expect(find.text('Forgot password?'), findsOneWidget);
        expect(find.text('Continue with Google'), findsOneWidget);

        expect(find.text('Try demo as Customer'), findsOneWidget);
        expect(find.text('Try demo as Arena Owner'), findsOneWidget);

        final googleBtn = find.text('Continue with Google');
        await tester.ensureVisible(googleBtn);
        await tester.tap(googleBtn);
        await tester.pump();
        expect(find.byType(SnackBar), findsOneWidget);
      },
    );

    for (final role in UserRole.values) {
      testWidgets(
        'One tap opens the ${role.name} demo, persists it and exits',
        (tester) async {
          await Hive.openBox(HiveBoxes.settingsBox, bytes: Uint8List(0));
          addTearDown(Hive.close);
          final container = ProviderContainer();
          addTearDown(container.dispose);
          final router = container.read(appRouterProvider);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp.router(routerConfig: router),
            ),
          );
          await tester.pumpAndSettle();
          router.go(AppRoutes.login);
          await tester.pumpAndSettle();
          final button = find.text(
            role == UserRole.owner
                ? 'Try demo as Arena Owner'
                : 'Try demo as Customer',
          );
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pump();
          expect(container.read(authProvider).isLoading, isTrue);
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
          expect(container.read(authProvider).user?.role, role);
          expect(LocalStorageService.instance.getCurrentUser()?.isDemo, isTrue);
          expect(
            router.routerDelegate.currentConfiguration.uri.path,
            role == UserRole.owner
                ? AppRoutes.ownerRoot
                : AppRoutes.customerRoot,
          );
          expect(find.text('Exit demo'), findsOneWidget);
          if (role == UserRole.owner) {
            expect(find.byTooltip('QR Check-In Scanner'), findsOneWidget);
            await tester.tap(find.text('Manage Ground'));
            await tester.pumpAndSettle();
            expect(find.byTooltip('Save Ground Details'), findsOneWidget);
          } else {
            expect(find.text('GroundBot'), findsOneWidget);
          }
          await tester.tap(find.text('Profile'));
          await tester.pumpAndSettle();
          expect(find.text('My Profile'), findsOneWidget);
          expect(find.text('Payment Methods'), findsOneWidget);
          expect(find.text('Dark Mode'), findsOneWidget);
          expect(find.text('Change password'), findsNothing);
          await tester.tap(find.text('Exit demo'));
          await tester.pumpAndSettle();
          expect(container.read(authProvider).user, isNull);
          expect(LocalStorageService.instance.getCurrentUser(), isNull);
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 2));
        },
      );
    }

    testWidgets('Toggles between Log In and Sign Up tabs smoothly', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(400, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: LoginScreen())),
      );
      await tester.pumpAndSettle();

      // Tap Sign Up tab
      final signUpTab = find.text('Sign Up');
      await tester.ensureVisible(signUpTab);
      await tester.tap(signUpTab);
      await tester.pumpAndSettle();

      expect(find.text('About you'), findsOneWidget);
      expect(find.text('Full Name'), findsOneWidget);
      expect(find.text('Phone Number'), findsOneWidget);
      expect(find.text('Account Role'), findsOneWidget);
    });
  });

  group('OTP Verification Screen Widget Tests', () {
    testWidgets(
      'Recovery checks for six digits and allows the user to correct their address',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: OtpVerificationScreen(
                email: 'player@example.invalid',
                recovery: true,
              ),
            ),
          ),
        );
        expect(find.text('Reset your password'), findsOneWidget);
        final field = find.byType(TextField);
        await tester.enterText(field, '123');
        await tester.tap(find.text('Verify & Continue'));
        await tester.pump();
        expect(find.text('Please enter all six digits.'), findsOneWidget);
        await tester.enterText(field, '012 345');
        await tester.pump();
        expect(find.text('Please enter all six digits.'), findsNothing);
        expect(tester.widget<TextField>(field).controller!.text, '012345');
        expect(find.text('Wrong email? Change it'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('Renders 6-digit OTP input, Verify button, and 30s countdown', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: OtpVerificationScreen(email: 'player@groundzero.sport'),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Verify Your Email'), findsOneWidget);
      expect(find.text('6-Digit Verification Code'), findsOneWidget);
      expect(find.text('Verify & Continue'), findsOneWidget);
      expect(find.textContaining('Resend in 30s'), findsOneWidget);
      expect(find.text('Wrong email? Change it'), findsOneWidget);
      expect(find.textContaining('player@groundzero.sport'), findsOneWidget);
      final field = find.byType(TextField);
      await tester.enterText(field, '123 456');
      await tester.pump();
      expect(tester.widget<TextField>(field).controller!.text, '123456');
      expect(
        tester.widget<TextField>(field).autofillHints,
        contains(AutofillHints.oneTimeCode),
      );
      await tester.pump(const Duration(seconds: 29));
      expect(find.text('Resend in 1s'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Resend OTP'), findsOneWidget);
    });
  });
}
