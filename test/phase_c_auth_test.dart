import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ground_zero/core/config/supabase_config.dart';
import 'package:ground_zero/core/services/auth_http.dart';
import 'package:ground_zero/core/utils/error_handler.dart';
import 'package:ground_zero/data/repositories/auth_repository.dart';
import 'package:ground_zero/data/repositories/repository_providers.dart';
import 'package:ground_zero/features/auth/models/user_model.dart';
import 'package:ground_zero/features/auth/screens/login_screen.dart';
import 'package:ground_zero/main.dart' show AuthOfflineBanner;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _SignupRepo extends MockAuthRepository {
  int calls = 0;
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
    calls++;
    throw const AuthException(
      'duplicate',
      code: 'email_exists',
      statusCode: '422',
    );
  }
}

void main() {
  final base = Uri.parse('https://project.example.invalid');
  test(
    'Android configuration distinguishes localhost, HTTP and missing key',
    () {
      String? issue(String url, [String key = 'fixture']) =>
          SupabaseConfig.configurationIssue(url, key, android: true);
      expect(issue('http://localhost:54321'), contains('device itself'));
      expect(issue('http://10.0.2.2:54321'), contains('HTTPS'));
      expect(issue('https://example.invalid/auth/v1'), contains('project URL'));
      expect(issue(base.toString(), ''), contains('public'));
      expect(issue(base.toString(), 'sb_secret_fixture'), contains('public'));
      expect(issue(base.toString()), isNull);
    },
  );

  for (final (status, code, body, expected, field) in [
    (
      400,
      'invalid_credentials',
      'Incorrect',
      'Invalid email or password',
      null,
    ),
    (400, 'email_not_confirmed', 'Pending', 'verify your email', null),
    (
      400,
      'validation_failed',
      'Invalid phone',
      'phone number',
      AuthField.phone,
    ),
    (
      400,
      'validation_failed',
      'Invalid email',
      'email address',
      AuthField.email,
    ),
    (422, 'weak_password', 'Password rejected', 'stronger', AuthField.password),
    (422, 'user_already_exists', 'duplicate', 'already has', AuthField.email),
    (401, 'invalid_api_key', 'Invalid API key', 'configuration', null),
    (429, 'over_request_rate_limit', 'Please wait', 'Too many requests', null),
    (408, 'timeout', 'late', 'timed out', null),
    (
      500,
      'unexpected_failure',
      'SocketException timed out',
      'unavailable',
      null,
    ),
    (502, 'unexpected_failure', 'Failed host lookup', 'unavailable', null),
  ]) {
    test(
      'Supabase login $status $code $body has specific feedback and no replay',
      () async {
        var attempts = 0;
        final transport = AuthHttp(
          base,
          client: MockClient((request) async {
            attempts++;
            return http.Response(
              '{"error_code":"$code","message":"$body"}',
              status,
            );
          }),
        );
        final client = SupabaseClient(
          base.toString(),
          'fixture',
          httpClient: transport,
        );
        addTearDown(client.dispose);
        await expectLater(
          client.auth.signInWithPassword(
            email: 'qa@example.invalid',
            password: 'fixture',
          ),
          throwsA(
            isA<AuthException>()
                .having(
                  AppErrorHandler.friendlyMessage,
                  'feedback',
                  contains(expected),
                )
                .having(AppErrorHandler.fieldFor, 'field', field),
          ),
        );
        expect(attempts, 1);
        expect(transport.offline.value, isFalse);
      },
    );
  }
  test(
    'safe read recovers after one backoff, a throttled read stays single',
    () async {
      var calls = 0;
      final transport = AuthHttp(
        base,
        backoff: Duration.zero,
        client: MockClient(
          (_) async => http.Response('', [500, 200, 429][calls++]),
        ),
      );
      final uri = base.resolve('/auth/v1/settings');
      expect((await transport.get(uri)).statusCode, 200);
      expect((await transport.get(uri)).statusCode, 429);
      expect(calls, 3);
    },
  );

  test('stalled request deadline triggers a credential-free check without resending', () async {
    var sends = 0;
    final transport = AuthHttp(
      base,
      timeout: const Duration(milliseconds: 20),
      client: MockClient((_) {
        sends++;
        return Completer<http.Response>().future;
      }),
      noNetwork: () async => true,
      probeFactory: () => MockClient((req) async {
        expect(req.method, 'HEAD');
        expect(req.headers.containsKey('apikey'), isFalse);
        expect(req.headers.containsKey('authorization'), isFalse);
        return http.Response('', 401);
      }),
    );
    await expectLater(
      transport.post(
        base.resolve('/auth/v1/verify'),
        headers: {'apikey': 'fixture', 'authorization': 'fixture'},
      ),
      throwsA(isA<TimeoutException>()),
    );
    expect(sends, 1);
    expect(transport.offline.value, isFalse);
  });

  test('concurrent probes share one request and stale failure cannot override successful login path', () async {
    final pending = Completer<http.Response>();
    var probes = 0;
    final transport = AuthHttp(
      base,
      client: MockClient((_) async => http.Response('', 400)),
      noNetwork: () async => true,
      probeFactory: () => MockClient((_) {
        probes++;
        return pending.future;
      }),
    );
    final first = transport.check();
    final second = transport.check();
    await transport.post(base.resolve('/auth/v1/token'));
    pending.completeError(http.ClientException('unreachable'));
    expect(await Future.wait([first, second]), [false, false]);
    expect(probes, 1);
  });

  testWidgets(
    'offline banner rechecks reachability without sending credentials',
    (tester) async {
      var online = false;
      final transport = AuthHttp(
        base,
        noNetwork: () async => true,
        probeFactory: () => MockClient((_) async {
          if (!online) throw http.ClientException('offline');
          return http.Response('', 401);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AuthOfflineBanner(transport: transport)),
        ),
      );
      await transport.check();
      await tester.pump();
      expect(find.text('You’re offline.'), findsOneWidget);
      online = true;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('You’re offline.'), findsNothing);
    },
  );

  testWidgets(
    'duplicate email returns to About you and Retry cannot submit a hidden password',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final repo = _SignupRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(home: LoginScreen(initialIsLogin: false)),
        ),
      );
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Test Player');
      await tester.enterText(fields.at(1), 'qa@example.invalid');
      await tester.enterText(fields.at(2), '03001234567');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.enterText(fields.first, 'Example!123');
      await tester.enterText(fields.last, 'Example!123');
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
      expect(repo.calls, 1);
      expect(find.text('1/2'), findsOneWidget);
      expect(find.textContaining('already has'), findsWidgets);
      await tester.enterText(fields.at(1), 'corrected@example.invalid');
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(repo.calls, 1);
      expect(find.text('2/2'), findsOneWidget);
      expect(
        tester.widget<TextField>(fields.first).controller!.text,
        'Example!123',
      );
    },
  );
}
