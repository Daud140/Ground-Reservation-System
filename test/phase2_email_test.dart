import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ground_zero/core/services/email_code.dart';
import 'package:ground_zero/data/repositories/auth_repository.dart';
import 'package:ground_zero/data/repositories/supabase_auth_repository.dart';
import 'package:ground_zero/features/auth/models/user_model.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const address = 'qa@example.invalid';
  const user = {
    'id': 'ee8cd221-670c-4138-99fa-26d2e0b1e014',
    'email': address,
    'aud': 'authenticated',
    'created_at': '2026-01-01T00:00:00Z',
    'app_metadata': {'provider': 'email'},
    'user_metadata': <String, dynamic>{},
  };
  for (final purpose in [OtpType.signup, OtpType.recovery]) {
    test('six-digit ${purpose.name} challenge through Supabase SDK', () async {
      var sent = false, redeemed = false, updated = false, exchanged = false;
      http.Response reply(Object body, [int status = 200]) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
      );
      final transport = MockClient((request) async {
        final body = request.body.isEmpty
            ? {}
            : jsonDecode(request.body) as Map;
        final route = request.url.pathSegments.last;
        if (route == 'email-code') {
          expect(body['purpose'], purpose.name);
          expect(body['email'], address);
          if (body['action'] == 'prepare') return reply({});
          if (body['code'] != '012345' || exchanged) return reply({}, 422);
          exchanged = true;
          return reply({'token_hash': 'fixture-reference'});
        }
        if (route == 'resend') {
          expect(body['type'], 'signup');
          expect(body['email'], address);
          expect(sent, isTrue);
          return reply({});
        }
        if (route == 'signup' || route == 'recover') {
          expect(route, purpose == OtpType.signup ? 'signup' : 'recover');
          expect(body['email'], address);
          sent = true;
          return reply(route == 'signup' ? user : {});
        }
        if (route == 'verify') {
          expect(
            body['type'],
            purpose == OtpType.signup ? 'email' : 'recovery',
          );
          expect(sent, isTrue);
          if (EmailCode.guarded) {
            expect(body['token_hash'], 'fixture-reference');
            expect(body['token'], isNull);
          } else {
            expect(body['email'], address);
            if (body['token'] != '012345' || redeemed) {
              return reply({
                'msg': 'Invalid or expired',
                'error_code': 'otp_expired',
              }, 403);
            }
          }
          redeemed = true;
          return reply({
            'access_token': 'test-access',
            'refresh_token': 'test-refresh',
            'expires_in': 3600,
            'token_type': 'bearer',
            'user': user,
          });
        }
        if (route == 'profiles') {
          return http.Response(
            jsonEncode([
              {...user, 'role': 'customer', 'full_name': 'QA'},
            ]),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        if (route == 'user' && request.method == 'PUT') {
          expect(redeemed, isTrue);
          expect(body['password'], 'Changed!1234');
          updated = true;
          return reply(user);
        }
        if (route == 'logout') return reply({});
        fail('Unexpected route $route');
      });
      SupabaseClient makeClient() => SupabaseClient(
        'https://example.invalid',
        'public-fixture',
        httpClient: transport,
        authOptions: const AuthClientOptions(
          autoRefreshToken: false,
          authFlowType: AuthFlowType.implicit,
        ),
      );
      final app = makeClient();
      final isolated = makeClient();
      addTearDown(app.dispose);
      addTearDown(isolated.dispose);
      final repo = SupabaseAuthRepository(client: app);
      const input = '  QA@example.invalid ';
      if (purpose == OtpType.signup) {
        await expectLater(
          repo.signUp(
            name: 'QA',
            email: input,
            phone: '',
            password: 'Sample!123',
            role: UserRole.customer,
          ),
          throwsA(isA<OtpVerificationRequiredException>()),
        );
        await repo.resendSignupOtp(email: input);
      } else {
        await repo.resetPassword(input);
      }
      final client = purpose == OtpType.signup ? app : isolated;
      for (final bad in ['12345', '123456']) {
        await expectLater(
          EmailCode.verify(client, input, bad, purpose),
          throwsA(isA<AuthException>()),
        );
        expect(client.auth.currentSession, isNull);
      }
      if (purpose == OtpType.signup) {
        final profile = await repo.verifySignupOtp(
          email: input,
          token: '012345',
        );
        expect(profile.email, address);
      } else {
        await EmailCode.verify(isolated, input, '012345', purpose);
        expect(app.auth.currentSession, isNull);
        await isolated.auth.updateUser(
          UserAttributes(password: 'Changed!1234'),
        );
        expect(updated, isTrue);
      }
      await client.auth.signOut(scope: SignOutScope.local);
      expect(client.auth.currentSession, isNull);
      await expectLater(
        EmailCode.verify(client, input, '012345', purpose),
        throwsA(isA<AuthException>()),
      );
    });
  }
  test(
    'offline demo cannot simulate delivery or approve arbitrary tokens',
    () async {
      final repo = MockAuthRepository();
      await expectLater(
        repo.signUp(
          name: 'QA',
          email: address,
          phone: '',
          password: 'Sample!123',
          role: UserRole.customer,
        ),
        throwsException,
      );
      await expectLater(repo.resetPassword(address), throwsException);
      await expectLater(repo.resendSignupOtp(email: address), throwsException);
      await expectLater(
        repo.verifySignupOtp(email: address, token: '123456'),
        throwsException,
      );
    },
  );
}
