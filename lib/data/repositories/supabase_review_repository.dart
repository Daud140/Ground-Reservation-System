import '../../core/utils/error_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/supabase_config.dart';
import '../../features/customer/models/review_model.dart';
import 'review_repository.dart';

/// Supabase PostgreSQL implementation of ReviewRepository.
class SupabaseReviewRepository implements ReviewRepository {
  SupabaseClient get _client => SupabaseConfig.client;

  @override
  Future<List<ReviewModel>> getReviewsForGround(String groundId) async {
    try {
      final rows = await _client
          .from('reviews')
          .select('*, profiles(full_name)')
          .eq('ground_id', groundId)
          .order('created_at', ascending: false);

      return List<Map<String, dynamic>>.from(rows).map((row) {
        final profile = row['profiles'] as Map<String, dynamic>?;
        return ReviewModel(
          id: row['id'] as String,
          groundId: row['ground_id'] as String,
          customerId: row['customer_id'] as String,
          customerName: profile?['full_name'] as String? ?? 'Player',
          rating: (row['rating'] as num).toDouble(),
          comment: row['comment'] as String,
          createdAt: DateTime.tryParse(row['created_at'] as String? ?? '') ?? DateTime.now(),
        );
      }).toList();
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to load reviews: ${e.message}');
    }
  }

  @override
  Future<void> addReview(ReviewModel review) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw Exception('Please sign in to submit a review.');
    }

    try {
      await _client.from('reviews').insert({
        'ground_id': review.groundId,
        'customer_id': user.id,
        'rating': review.rating,
        'comment': review.comment.trim(),
      });
    } on PostgrestException catch (e) {
      AppErrorHandler.logDatabaseError(e);
      throw Exception('Failed to submit review: ${e.message}');
    }
  }
}
