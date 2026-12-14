import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ground_zero/core/services/auth_http.dart';
import 'package:ground_zero/core/utils/error_handler.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final base = Uri.parse('https://example.invalid');
  test('safe user lookup retries only once and preserves headers', () async {
    var attempts = 0;
    final client = AuthHttp(
      base,
      backoff: Duration.zero,
      client: MockClient((request) async {
        expect(request.headers['apikey'], 'fixture');
        attempts++;
        return http.Response('busy', 503);
      }),
    );
    final result = await client.get(
      base.resolve('/auth/v1/user'),
      headers: {'apikey': 'fixture'},
    );
    expect(result.statusCode, 503);
    expect(attempts, 2);
  });

  for (final signup in [true, false]) {
    test(
      'SMTP 500 during ${signup ? "signup" : "recovery"} never triggers a second email',
      () async {
        var attempts = 0;
        final transport = AuthHttp(
          base,
          client: MockClient((request) async {
            attempts++;
            expect(
              request.url.path,
              signup ? '/auth/v1/signup' : '/auth/v1/recover',
            );
            return http.Response(
              '{"message":"Error sending confirmation email"}',
              500,
            );
          }),
        );
        final client = SupabaseClient(
          base.toString(),
          'fixture',
          authOptions: const AuthClientOptions(
            authFlowType: AuthFlowType.implicit,
          ),
          httpClient: transport,
        );
        addTearDown(client.dispose);
        const address = 'qa@example.invalid';
        await expectLater(
          signup
              ? client.auth.signUp(email: address, password: 'Fixture!123')
              : client.auth.resetPasswordForEmail(address),
          throwsA(
            isA<AuthException>().having(
              AppErrorHandler.friendlyMessage,
              'message',
              contains('send the code'),
            ),
          ),
        );
        expect(attempts, 1);
        expect(transport.offline.value, false);
      },
    );
  }

  for (final disconnected in [true, false]) {
    test(
      'timeout and offline distinguished when disconnected=$disconnected',
      () async {
        final transport = AuthHttp(
          base,
          client: MockClient((_) async => throw TimeoutException('test')),
          noNetwork: () async => disconnected,
          probeFactory: () => MockClient((request) async {
            expect(request.headers.containsKey('authorization'), false);
            throw http.ClientException('unreachable');
          }),
        );
        final client = SupabaseClient(
          base.toString(),
          'fixture',
          authOptions: const AuthClientOptions(
            authFlowType: AuthFlowType.implicit,
          ),
          httpClient: transport,
        );
        addTearDown(client.dispose);
        await expectLater(
          client.auth.resetPasswordForEmail('qa@example.invalid'),
          throwsA(
            isA<AuthException>().having(
              AppErrorHandler.friendlyMessage,
              'message',
              contains(disconnected ? 'offline' : 'timed out'),
            ),
          ),
        );
        expect(transport.offline.value, disconnected);
      },
    );
  }
  test('validation and duplicate accounts attach to fields', () {
    expect(
      AppErrorHandler.fieldFor(
        const AuthException('validation', code: 'weak_password'),
      ),
      AuthField.password,
    );
    expect(
      AppErrorHandler.fieldFor(
        const AuthException('duplicate', code: 'user_already_exists'),
      ),
      AuthField.email,
    );
    expect(
      AppErrorHandler.fieldFor(
        const AuthException('invalid phone', statusCode: '422'),
      ),
      AuthField.phone,
    );
    expect(
      AppErrorHandler.friendlyMessage(
        const AuthException('busy', statusCode: '429'),
      ),
      contains('Too many'),
    );
    expect(
      AppErrorHandler.friendlyMessage(const FormatException('bad response')),
      contains('unexpected'),
    );
  });
}
