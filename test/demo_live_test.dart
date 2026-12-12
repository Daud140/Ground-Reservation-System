// Opt in explicitly. This test signs in only the two public fixture accounts.
import 'package:flutter_test/flutter_test.dart';
import 'package:ground_zero/core/config/supabase_config.dart';
import 'package:ground_zero/data/repositories/supabase_auth_repository.dart';
import 'package:ground_zero/features/auth/models/user_model.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  for (final role in UserRole.values) {
    test('Hosted ${role.name} demo signs in, restores and exits', () async {
      final client = SupabaseClient(SupabaseConfig.url, SupabaseConfig.anonKey);
      final repo = SupabaseAuthRepository(client: client);
      try {
        final user = await repo.quickDemoLogin(role);
        expect(user.isDemo, isTrue);
        expect(user.role, role);
        expect(user.phone, isEmpty);
        expect(client.auth.currentSession!.user.id, user.id);
        expect((await repo.getCurrentUser())?.role, role);
        final rows = await client.from('bookings').select('owner_id,customer_id');
        expect(rows, isNotEmpty);
        for (final row in rows) {
          expect(row['owner_id'], UserModel.demoOwnerId);
          expect(row['customer_id'], UserModel.demoCustomerId);
        }
        await repo.signOut();
        expect(client.auth.currentSession, isNull);
      } finally {
        if (client.auth.currentSession != null) await repo.signOut();
        await client.dispose();
      }
    }, skip: !const bool.fromEnvironment('TEST_LIVE_DEMOS'));
  }
}