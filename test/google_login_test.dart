import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ground_zero/core/router/app_router.dart';
import 'package:ground_zero/core/router/route_names.dart';
import 'package:ground_zero/core/utils/error_handler.dart';
import 'package:ground_zero/data/repositories/auth_repository.dart';
import 'package:ground_zero/data/repositories/repository_providers.dart';
import 'package:ground_zero/features/auth/models/user_model.dart';
import 'package:ground_zero/features/auth/providers/auth_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _GoogleRepo extends MockAuthRepository implements GoogleAuthRepository {
  UserModel? user;
  bool cancel = false;
  @override
  Future<UserModel?> getCurrentUser() async => user;
  @override
  Future<UserModel> signInWithGoogle() async {
    if (cancel) throw Exception('Google sign-in cancelled.');
    return user ??= const UserModel(
      id: 'test',
      name: 'Player',
      email: 'test@example.invalid',
      phone: '',
      role: UserRole.customer,
      needsInitialRole: true,
    );
  }

  @override
  Future<UserModel> setInitialRole(UserRole role) async {
    return user = UserModel(
      id: 'test',
      name: 'Player',
      email: 'test@example.invalid',
      phone: '',
      role: role,
    );
  }
}

void main() {
  for (final role in UserRole.values) {
    testWidgets(
      'Google sign-in skips OTP and requires a single ${role.name} selection',
      (tester) async {
        final repo = _GoogleRepo();
        final container = ProviderContainer(
          overrides: [authRepositoryProvider.overrideWithValue(repo)],
        );
        addTearDown(container.dispose);
        final router = container.read(appRouterProvider);
        String path() => router.routerDelegate.currentConfiguration.uri.path;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pump();
        router.go(AppRoutes.login);
        await tester.pumpAndSettle();
        final google = find.text('Continue with Google');
        await tester.ensureVisible(google);
        await tester.tap(google);
        await tester.pumpAndSettle();
        expect(path(), AppRoutes.roleSelection);
        expect(find.text('Final step'), findsOneWidget);
        router.go(AppRoutes.ownerRoot);
        await tester.pumpAndSettle();
        expect(path(), AppRoutes.roleSelection);
        if (role == UserRole.owner) {
          final owner = find.text('I own a ground');
          await tester.ensureVisible(owner);
          await tester.tap(owner);
          await tester.pumpAndSettle();
        }
        await tester.tap(
          find.text(
            role == UserRole.owner ? 'Continue as Owner' : 'Continue as Player',
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(
          path(),
          role == UserRole.owner ? AppRoutes.ownerRoot : AppRoutes.customerRoot,
        );
        expect(repo.user!.needsInitialRole, isFalse);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 2));
      },
    );
  }
  test('Cancelling clears loading without starting a session', () async {
    final repo = _GoogleRepo()..cancel = true;
    final container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    container.read(authProvider);
    await Future<void>.delayed(Duration.zero);
    await expectLater(
      container.read(authProvider.notifier).signInWithGoogle(),
      throwsException,
    );
    expect(container.read(authProvider).isLoading, isFalse);
    expect(container.read(authProvider).user, isNull);
  });
  test('Existing account and offline failures have actionable messages', () {
    expect(
      AppErrorHandler.friendlyMessage(
        const AuthException('conflict', code: 'email_exists'),
      ),
      contains('Forgot password'),
    );
    expect(
      AppErrorHandler.friendlyMessage(Exception('Failed host lookup')),
      contains('internet'),
    );
  });
}
