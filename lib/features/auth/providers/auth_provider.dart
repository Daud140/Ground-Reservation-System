import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/repository_providers.dart';
import '../models/user_model.dart';

class AuthState {
  final UserModel? user;
  final bool restoring;
  final bool isLoading;
  final String? errorMessage;

  const AuthState({
    this.user,
    this.restoring = false,
    this.isLoading = false,
    this.errorMessage,
  });

  bool get isAuthenticated => user != null;
  bool get isCustomer => user?.isCustomer ?? false;
  bool get isOwner => user?.isOwner ?? false;

  AuthState copyWith({
    UserModel? user,
    bool? isLoading,
    String? errorMessage,
    bool clearUser = false,
  }) {
    return AuthState(
      user: clearUser ? null : (user ?? this.user),
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
    );
  }
}

class AuthNotifier extends Notifier<AuthState> {
  @override
  AuthState build() {
    // Check for stored active session on startup
    Future.microtask(() => checkCurrentUser());
    return const AuthState(restoring: true);
  }

  Future<void> checkCurrentUser() async {
    // Keep the splash visible until session restoration finishes.
    try {
      final repo = ref.read(authRepositoryProvider);
      final user = await repo.getCurrentUser();
      state = state.copyWith(user: user, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, errorMessage: e.toString());
    }
  }

  Future<void> signInWithGoogle() =>
      _googleAction((repo) => repo.signInWithGoogle());

  Future<void> setInitialRole(UserRole role) =>
      _googleAction((repo) => repo.setInitialRole(role));

  Future<void> _googleAction(
    Future<UserModel> Function(GoogleAuthRepository) run,
  ) async {
    if (state.isLoading) return;
    final repo = ref.read(authRepositoryProvider);
    if (repo is! GoogleAuthRepository) {
      throw Exception(
        'Google sign-in requires a connection to GroundZero. Use email or demo mode.',
      );
    }
    state = state.copyWith(isLoading: true);
    try {
      state = AuthState(user: await run(repo as GoogleAuthRepository));
    } catch (_) {
      state = state.copyWith(isLoading: false);
      rethrow;
    }
  }

  Future<void> signIn(String email, String password) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(authRepositoryProvider);
      final user = await repo.signIn(email: email, password: password);
      state = state.copyWith(user: user, isLoading: false);
    } on OtpVerificationRequiredException {
      state = state.copyWith(isLoading: false, errorMessage: null);
      rethrow;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.toString().replaceFirst('Exception: ', ''),
      );
      rethrow;
    }
  }

  Future<void> signUp({
    required String name,
    required String email,
    required String phone,
    required String password,
    required UserRole role,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(authRepositoryProvider);
      final user = await repo.signUp(
        name: name,
        email: email,
        phone: phone,
        password: password,
        role: role,
      );
      state = state.copyWith(user: user, isLoading: false);
    } on OtpVerificationRequiredException {
      state = state.copyWith(isLoading: false, errorMessage: null);
      rethrow;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.toString().replaceFirst('Exception: ', ''),
      );
      rethrow;
    }
  }

  Future<void> verifySignupOtp({
    required String email,
    required String token,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(authRepositoryProvider);
      final user = await repo.verifySignupOtp(email: email, token: token);
      state = state.copyWith(user: user, isLoading: false);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.toString().replaceFirst('Exception: ', ''),
      );
      rethrow;
    }
  }

  Future<void> resendSignupOtp(String email) async {
    final repo = ref.read(authRepositoryProvider);
    await repo.resendSignupOtp(email: email);
  }

  Future<void> quickDemoLogin(UserRole role) async {
    if (state.isLoading || state.restoring) return;
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(authRepositoryProvider);
      final user = await repo.quickDemoLogin(role);
      if (!user.isDemo || user.role != role || user.needsInitialRole) {
        await repo.signOut();
        throw StateError('Unexpected demo profile');
      }
      state = AuthState(user: user);
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'This demo is unavailable. Please try again or sign in with your account.',
      );
    }
  }

  Future<void> signOut() async {
    try {
      final repo = ref.read(authRepositoryProvider);
      await repo.signOut();
      state = const AuthState();
    } catch (error) {
      state = state.copyWith(
        errorMessage: 'Could not log out. Check your connection and retry.',
      );
      rethrow;
    }
  }

  Future<void> resetPassword(String email) async {
    final repo = ref.read(authRepositoryProvider);
    await repo.resetPassword(email);
  }

  Future<void> updateProfile({
    required String name,
    required String phone,
    String? avatarUrl,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final repo = ref.read(authRepositoryProvider);
      final updated = await repo.updateProfile(
        name: name,
        phone: phone,
        avatarUrl: avatarUrl,
      );
      state = state.copyWith(user: updated, isLoading: false);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.toString().replaceFirst('Exception: ', ''),
      );
      rethrow;
    }
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);
