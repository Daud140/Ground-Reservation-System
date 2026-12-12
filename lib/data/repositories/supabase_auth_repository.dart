import '../../core/utils/error_handler.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_config.dart';
import '../../features/auth/models/user_model.dart';
import 'auth_repository.dart';
import '../../core/services/google_login.dart';

/// Supabase Authentication + Profiles repository.
class SupabaseAuthRepository implements AuthRepository, GoogleAuthRepository {
  SupabaseAuthRepository({SupabaseClient? client}) : _client = client ?? SupabaseConfig.client;
  final SupabaseClient _client;

  UserModel _mapProfileRow(Map<String, dynamic> row) {
    return UserModel(
      id: row['id'] as String,
      needsInitialRole: row['initial_role_pending'] == true,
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

  Future<UserModel> _fetchProfile(User authUser) async {
    final existing = await _client
        .from('profiles')
        .select()
        .eq('id', authUser.id)
        .maybeSingle();

    if (authUser.appMetadata['provider'] == 'google' &&
        existing?['initial_role_pending'] is! bool) {
      throw Exception('Google account setup is unavailable. Please try again later.');
    }
    if (existing != null) {
      return _mapProfileRow(existing);
    }

    throw Exception('Your profile is unavailable. Please sign in again.');
  }

  @override
  Future<UserModel> signInWithGoogle() async {
    final token = await GoogleLogin.idToken();
    final result = await _client.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: token,
    );
    if (result.user == null || result.session == null) {
      throw Exception('Google sign-in did not finish. Please retry.');
    }
    return _fetchProfile(result.user!);
  }

  @override
  Future<UserModel> setInitialRole(UserRole role) async {
    final user = _client.auth.currentUser;
    if (user == null) throw Exception('Sign in again to choose a role.');
    try {
      await _client.rpc('set_initial_role', params: {'p_role': role.name});
    } on PostgrestException catch (error) {
      // A previous request may have committed before losing connectivity.
      if (error.code != '42501') rethrow;
      final saved = await _fetchProfile(user);
      if (saved.needsInitialRole) rethrow;
      return saved;
    }
    return _fetchProfile(user);
  }

  @override
  Future<UserModel?> getCurrentUser() async {
    final authUser = _client.auth.currentUser;
    if (authUser == null) return null;
    try {
      return await _fetchProfile(authUser);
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
      return await _fetchProfile(user);
    } on AuthException catch (e) {
      if (e.code == 'email_not_confirmed') {
        try {
          await resendSignupOtp(email: email);
        } on AuthException catch (error) {
          if (error.statusCode != '429') rethrow;
          AppErrorHandler.logAuthError(error);
        }
        throw OtpVerificationRequiredException(email.trim().toLowerCase());
      }
      rethrow;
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
        throw OtpVerificationRequiredException(email.trim().toLowerCase());
      }

      return await _fetchProfile(user);
    } on OtpVerificationRequiredException {
      rethrow;
    } on AuthException catch (e) {
      if (e.message.toLowerCase().contains('already registered')) {
        AppErrorHandler.logAuthError(e);
        throw Exception(
          'An account with this email already exists. Please sign in instead.',
        );
      }
      rethrow;
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Unable to create account right now. Please try again.');
    }
  }

  @override
  Future<UserModel> verifySignupOtp({
    required String email,
    required String token,
  }) async {
    try {
      final response = await _client.auth.verifyOTP(
        type: OtpType.signup,
        email: email.trim().toLowerCase(),
        token: token.trim(),
      );

      final user = response.user;
      if (user == null || response.session == null) {
        throw Exception(
          'Verification failed. Please check your 6-digit code and try again.',
        );
      }

      return await _fetchProfile(user);
    } on AuthException {
      rethrow;
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('Network error during verification. Please try again.');
    }
  }

  @override
  Future<void> resendSignupOtp({required String email}) async {
    try {
      await _client.auth.resend(
        type: OtpType.signup,
        email: email.trim().toLowerCase(),
      );
    } on AuthException {
      rethrow;
    } catch (_) {
      throw Exception('Unable to resend OTP right now. Check your connection.');
    }
  }

  @override
  Future<void> signOut() async {
    final id = _client.auth.currentUser?.id;
    final demo = id == UserModel.demoCustomerId || id == UserModel.demoOwnerId;
    await _client.auth.signOut(scope: demo ? SignOutScope.local : SignOutScope.global);
  }

  @override
  Future<UserModel> quickDemoLogin(UserRole role) async {
    final email = role == UserRole.customer
        ? 'customer@groundzero.sport'
        : 'owner@groundzero.sport';
    try {
      final user = await signIn(email: email, password: '123456');
      if (!user.isDemo || user.role != role || user.needsInitialRole) {
        throw StateError('Unexpected demo profile');
      }
      return user;
    } catch (_) {
      if (_client.auth.currentUser?.email == email) {
        await _client.auth.signOut(scope: SignOutScope.local);
      }
      rethrow;
    }
  }

  @override
  Future<void> resetPassword(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(email.trim().toLowerCase());
    } on AuthException catch (e) {
      if (e.code == 'user_not_found' || e.code == 'email_not_confirmed') return;
      rethrow;
    } catch (_) {
      throw Exception(
        'Could not request a code. Check your connection and retry.',
      );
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
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to update profile: ${e.message}');
    } catch (_) {
      throw Exception('Unable to update profile right now.');
    }
  }
}
