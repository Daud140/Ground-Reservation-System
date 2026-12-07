import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/supabase_config.dart';
import '../../features/auth/models/user_model.dart';
import 'auth_repository.dart';

/// Supabase Authentication + Profiles repository.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseClient get _client => SupabaseConfig.client;

  UserModel _mapProfileRow(Map<String, dynamic> row) {
    return UserModel(
      id: row['id'] as String,
      name: row['full_name'] as String? ?? 'Player',
      email: row['email'] as String? ?? '',
      phone: row['phone'] as String? ?? '',
      role: UserRole.values.firstWhere(
        (r) => r.name == row['role'],
        orElse: () => UserRole.customer,
      ),
      avatarUrl: row['avatar_url'] as String?,
    );
  }

  Future<UserModel> _fetchOrCreateProfile(User authUser) async {
    final existing = await _client
        .from('profiles')
        .select()
        .eq('id', authUser.id)
        .maybeSingle();

    if (existing != null) {
      return _mapProfileRow(existing);
    }

    final meta = authUser.userMetadata ?? {};
    final roleStr = (meta['role'] as String?) ?? 'customer';
    final safeRole = roleStr == 'owner' ? 'owner' : 'customer';
    final fullName = (meta['full_name'] as String?)?.trim().isNotEmpty == true
        ? (meta['full_name'] as String).trim()
        : (authUser.email?.split('@').first ?? 'Player');
    final phone = (meta['phone'] as String?) ?? '';

    final inserted = await _client
        .from('profiles')
        .upsert({
          'id': authUser.id,
          'full_name': fullName,
          'email': (authUser.email ?? '').toLowerCase(),
          'phone': phone,
          'role': safeRole,
        })
        .select()
        .single();

    return _mapProfileRow(inserted);
  }

  @override
  Future<UserModel?> getCurrentUser() async {
    final authUser = _client.auth.currentUser;
    if (authUser == null) return null;
    try {
      return await _fetchOrCreateProfile(authUser);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<UserModel> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: email.trim().toLowerCase(),
        password: password,
      );
      final user = response.user;
      if (user == null) {
        throw Exception('Login failed. Please verify your credentials.');
      }
      return await _fetchOrCreateProfile(user);
    } on AuthException catch (e) {
      if (e.message.toLowerCase().contains('invalid login credentials')) {
        throw Exception('Invalid email or password. Please try again.');
      }
      throw Exception(e.message);
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Unable to sign in right now. Check your connection.');
    }
  }

  @override
  Future<UserModel> signUp({
    required String name,
    required String email,
    required String phone,
    required String password,
    required UserRole role,
  }) async {
    try {
      final response = await _client.auth.signUp(
        email: email.trim().toLowerCase(),
        password: password,
        data: {
          'full_name': name.trim(),
          'phone': phone.trim(),
          'role': role.name,
        },
      );

      final user = response.user;
      if (user == null) {
        throw Exception('Registration failed. Please try again.');
      }

      if (response.session == null) {
        throw Exception(
          'Account created! Please check your email to confirm your account before logging in.',
        );
      }

      return await _fetchOrCreateProfile(user);
    } on AuthException catch (e) {
      if (e.message.toLowerCase().contains('already registered')) {
        throw Exception('An account with this email already exists. Please sign in instead.');
      }
      throw Exception(e.message);
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Unable to create account right now. Please try again.');
    }
  }

  @override
  Future<void> signOut() async {
    await _client.auth.signOut();
  }

  @override
  Future<UserModel> quickDemoLogin(UserRole role) async {
    final email = role == UserRole.customer
        ? 'customer@groundzero.sport'
        : 'owner@groundzero.sport';
    return signIn(email: email, password: '123456');
  }

  @override
  Future<void> resetPassword(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(email.trim().toLowerCase());
    } on AuthException catch (e) {
      throw Exception(e.message);
    } catch (_) {
      throw Exception('Unable to send password reset email right now.');
    }
  }

  @override
  Future<UserModel> updateProfile({
    required String name,
    required String phone,
    String? avatarUrl,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw Exception('You must be signed in to update your profile.');
    }

    try {
      final payload = <String, dynamic>{
        'full_name': name.trim(),
        'phone': phone.trim(),
      };
      if (avatarUrl != null) {
        payload['avatar_url'] = avatarUrl;
      }

      final updated = await _client
          .from('profiles')
          .update(payload)
          .eq('id', user.id)
          .select()
          .single();

      return _mapProfileRow(updated);
    } on PostgrestException catch (e) {
      throw Exception('Failed to update profile: ${e.message}');
    } catch (_) {
      throw Exception('Unable to update profile right now.');
    }
  }
}
