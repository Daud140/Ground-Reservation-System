import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/config/supabase_config.dart';
import 'auth_repository.dart';
import 'ground_repository.dart';
import 'booking_repository.dart';
import 'review_repository.dart';
import 'ai_repository.dart';
import 'checkin_repository.dart';
import 'payment_repository.dart';
import 'supabase_auth_repository.dart';
import 'supabase_ground_repository.dart';
import 'supabase_booking_repository.dart';
import 'supabase_review_repository.dart';
import 'gemini_ai_repository.dart';

// =============================================================================
// RIVERPOD REPOSITORY PROVIDERS
// Automatically uses Supabase when SUPABASE_URL & SUPABASE_ANON_KEY are configured,
// and falls back to offline Hive/Mock repositories during local tests or offline mode.
// =============================================================================

/// Provides the active AuthRepository implementation
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (SupabaseConfig.isReady) {
    return SupabaseAuthRepository();
  }
  return MockAuthRepository();
});

/// Provides the active GroundRepository implementation
final groundRepositoryProvider = Provider<GroundRepository>((ref) {
  if (SupabaseConfig.isReady) {
    return SupabaseGroundRepository();
  }
  return MockGroundRepository();
});

/// Provides the active BookingRepository implementation
final bookingRepositoryProvider = Provider<BookingRepository>((ref) {
  if (SupabaseConfig.isReady) {
    return SupabaseBookingRepository();
  }
  return MockBookingRepository();
});

/// Provides the active ReviewRepository implementation
final reviewRepositoryProvider = Provider<ReviewRepository>((ref) {
  if (SupabaseConfig.isReady) {
    return SupabaseReviewRepository();
  }
  return MockReviewRepository();
});

/// Provides the active AiRepository implementation (Gemini Cloud with intelligent fallback)
final aiRepositoryProvider = Provider<AiRepository>((ref) {
  return GeminiAiRepository();
});

/// Provides the active CheckInRepository implementation
final checkInRepositoryProvider = Provider<CheckInRepository>((ref) {
  if (SupabaseConfig.isReady) {
    return SupabaseCheckInRepository();
  }
  return MockCheckInRepository(ref.read(bookingRepositoryProvider));
});

/// Provides the active PaymentRepository implementation
final paymentRepositoryProvider = Provider<PaymentRepository>((ref) {
  if (SupabaseConfig.isReady) {
    return SupabasePaymentRepository();
  }
  return MockPaymentRepository(ref.read(bookingRepositoryProvider));
});
